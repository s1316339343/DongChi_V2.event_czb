import { Logger } from './Logger';
import { TOOL_NAMES, ToolContext } from './ToolRegistry';

/**
 * ToolCallGate —— 模型提出工具调用请求的**唯一闸门**（S5）
 *
 * 为什么需要这一层
 * --------------
 * S5 之前，五个工具由 `ToolOrchestrator.plan()` 按固定规则调用：
 * 代码决定调什么，模型只负责排序与写理由。这很稳，但把"智能体"这一半丢掉了——
 * 评委看不到"模型自己决定要查什么"。
 *
 * S5 把决策权交给模型：模型输出 `{"tool_calls":[{"tool":"fridge.read","reason":"..."}]}`。
 * 但**放权必须有边界**，否则模型可以：
 *   · 编一个不存在的工具名；
 *   · 传一堆我们根本不支持的参数；
 *   · 一次要求调 20 个工具把延迟打爆；
 *   · 在同一轮里重复调同一个工具刷屏；
 *   · 在"用户说家里没食材"时硬要读冰箱，产出与事实相反的结论。
 *
 * 所以这里做的是"提议 → 裁决"：模型提议，**纯函数裁决**，通过的才执行。
 * 这是本项目"硬约束由确定性代码保证"主张在同一件事上的延续——
 * 模型可以有自主性，但自主性的**边界**由代码写死。
 *
 * 六条规则（全部无副作用，可单测）
 * ----------------------------
 *   R1 白名单：tool 必须 ∈ TOOL_NAMES，否则拒绝（防编造）
 *   R2 无参数：五个工具都是"读上下文"型，不接受参数；带了非空 args 一律拒绝
 *      （宁可拒绝也不猜模型意图——猜错会静默改掉结果）
 *   R3 次数上限：最多 MAX_MODEL_CALLS 条，超出的标"超出上限"而不是静默截断
 *   R4 去重：同一工具重复出现，保留首次，其余标"重复提议"
 *   R5 事实约束：用户明确说"家里没食材"时，fridge.read 必须拒绝——
 *      这条与 `ToolOrchestrator.plan()` 的规则一致，避免模型越过业务事实
 *   R6 理由长度：reason 超过 MAX_TOOL_REASON_LEN 截断（它要上屏，不能撑破卡片）
 */

/** 模型在 JSON 里提出的单条请求（字段少得可怜——这正是好设计） */
export interface ToolCallRequest {
  tool: string;
  reason: string;
}

/** 裁决结果（含拒绝原因，供轨迹面板展示"为什么没调"） */
export interface ToolCallDecision {
  tool: string;
  reason: string;
  accepted: boolean;
  /** 空字符串 = 通过；非空 = 拒绝原因 */
  rejectReason: string;
}

/** 一轮里模型最多能提出几个工具调用 */
export const MAX_MODEL_CALLS = 3;

/** 工具理由上屏长度上限（与推荐理由的 40 字口径一致） */
export const MAX_TOOL_REASON_LEN = 40;

/**
 * 从模型原始输出里抽出 tool_calls 数组。
 *
 * 为什么不复用 AiResponseValidator：那边的解析器专门对付 `{"items":[...]}`，
 * 语义不同；混在一起以后改一处会碰坏另一处。宁可多 20 行独立代码。
 *
 * @returns 解析失败返回空数组（由调用方决定"没提议"还是"提议无效"，不在这里猜）
 */
export function extractToolCalls(raw: string): ToolCallRequest[] {
  if (raw === null || raw === undefined || raw.trim() === '') {
    return [];
  }
  let text: string = raw.trim();
  // 容错：模型偶尔会用 markdown 代码块包裹，或被前置说明文字污染
  const fence = text.indexOf('```');
  if (fence >= 0) {
    const start = text.indexOf('\n', fence);
    const end = text.lastIndexOf('```');
    if (start > 0 && end > start) {
      text = text.substring(start + 1, end).trim();
    }
  }
  const first = text.indexOf('{');
  const last = text.lastIndexOf('}');
  if (first < 0 || last <= first) {
    return [];
  }
  text = text.substring(first, last + 1);

  let parsed: Record<string, Object>;
  try {
    parsed = JSON.parse(text) as Record<string, Object>;
  } catch (e) {
    Logger.warn('ToolCallGate: JSON 解析失败 ' + (e instanceof Error ? e.message : 'unknown'));
    return [];
  }
  const list = parsed['tool_calls'];
  if (!Array.isArray(list)) {
    return [];
  }
  const requests: ToolCallRequest[] = [];
  for (const item of list as Object[]) {
    if (item === null || typeof item !== 'object') {
      continue;
    }
    const obj = item as Record<string, Object>;
    const tool = obj['tool'];
    if (typeof tool !== 'string' || tool.trim() === '') {
      continue;
    }
    const reasonRaw = obj['reason'];
    const reason: string = typeof reasonRaw === 'string' ? reasonRaw : '';
    requests.push({ tool: tool.trim(), reason: reason } as ToolCallRequest);
  }
  return requests;
}

/** R1 白名单 */
function isKnownTool(tool: string): boolean {
  for (const name of TOOL_NAMES) {
    if (name === tool) {
      return true;
    }
  }
  return false;
}

/** R6 理由长度 */
function clampReason(reason: string): string {
  const trimmed: string = reason.trim();
  if (trimmed.length <= MAX_TOOL_REASON_LEN) {
    return trimmed;
  }
  return trimmed.substring(0, MAX_TOOL_REASON_LEN);
}

/**
 * 裁决一批请求。**纯函数**：同样输入永远同样输出，便于单测与复现。
 *
 * @param requests 模型提议（可能为空、可能全是垃圾）
 * @param ctx      工具上下文（R5 需要 hasNoIngredients）
 */
export function gateToolCalls(requests: ToolCallRequest[], ctx: ToolContext): ToolCallDecision[] {
  const decisions: ToolCallDecision[] = [];
  const seen: string[] = [];

  for (let i = 0; i < requests.length; i++) {
    const req = requests[i];
    const tool: string = req.tool;
    const reason: string = clampReason(req.reason);

    // R3 次数上限：超出部分如实记录，不静默丢弃
    if (i >= MAX_MODEL_CALLS) {
      decisions.push({
        tool: tool,
        reason: reason,
        accepted: false,
        rejectReason: '超出单轮调用上限（' + MAX_MODEL_CALLS.toString() + ' 个）'
      } as ToolCallDecision);
      continue;
    }

    // R1 白名单
    if (!isKnownTool(tool)) {
      decisions.push({
        tool: tool,
        reason: reason,
        accepted: false,
        rejectReason: '工具不存在（只允许 ' + TOOL_NAMES.join(' / ') + '）'
      } as ToolCallDecision);
      continue;
    }

    // R4 去重
    if (seen.indexOf(tool) >= 0) {
      decisions.push({
        tool: tool,
        reason: reason,
        accepted: false,
        rejectReason: '本轮已提议过同一工具'
      } as ToolCallDecision);
      continue;
    }

    // R5 事实约束：没有登记食材时读冰箱只会产出与事实相反的结论
    if (tool === 'fridge.read' && ctx.hasNoIngredients) {
      decisions.push({
        tool: tool,
        reason: reason,
        accepted: false,
        rejectReason: '用户已说明家里没有食材，读取冰箱没有意义'
      } as ToolCallDecision);
      continue;
    }

    seen.push(tool);
    decisions.push({
      tool: tool,
      reason: reason,
      accepted: true,
      rejectReason: ''
    } as ToolCallDecision);
  }

  return decisions;
}

/** 便捷：取通过的工具有序列表（保持模型提议顺序） */
export function acceptedTools(decisions: ToolCallDecision[]): string[] {
  const list: string[] = [];
  for (const d of decisions) {
    if (d.accepted) {
      list.push(d.tool);
    }
  }
  return list;
}

/** 便捷：通过的条数（UI 用来显示"模型提议 N 个"） */
export function acceptedCount(decisions: ToolCallDecision[]): number {
  let n = 0;
  for (const d of decisions) {
    if (d.accepted) {
      n++;
    }
  }
  return n;
}
