import { common } from '@kit.AbilityKit';
import { DbService, DecisionRecord } from './DbService';
import { AiDish, RecommendConditions } from './DishTypes';
import { Logger } from './Logger';

/**
 * ToolRegistry — 五个"自控工具"（C5）
 *
 * 什么叫"自控"
 * ------------
 * 这些工具**不调用模型**：每个都是确定性代码，输入是用户条件与当前候选，
 * 输出是可核对的事实（几样食材、省多少钱、缺什么、最近爱吃什么）。
 * 模型的职责仍然只是"在候选内排序并写理由"（技术文档三层架构的第三层）。
 *
 * 为什么不把"选哪个工具"交给模型的 function calling
 * ------------------------------------------------
 * 这是一个刻意的取舍，必须写清楚：
 *   1. 本项目三条架构原则里，第二层是"确定性约束求解"。让模型决定"要不要查冰箱"
 *      等于把安全性与完整性交给一个可能跳步的组件；
 *   2. 模型支持 function calling 是一回事，**它会不会漏调**是另一回事——
 *      漏调不会报错，只会让结果悄悄变差，这类失败最难发现；
 *   3. 五个工具的调用顺序是**结构决定的**（先有候选，才算成本与清单），
 *      不是语义判断，不需要模型参与。
 * 所以：工具调用是**确定性编排**（ToolOrchestrator），模型只在第三层做语义。
 * 这与技术文档 9.7 的结论一致——AI 的增量在"理由言之有物"，不在"决定流程"。
 *
 * 每个工具都必须能在失败时说清原因（C6 要求"禁止静默"）。
 */

/** 一次工具调用的轨迹（C7 直接上屏） */
export interface ToolTrace {
  tool: string;
  /** 面向用户的一句话，如「已读取你的冰箱：3 样食材」 */
  label: string;
  ok: boolean;
  ms: number;
  /** 失败原因或关键结论 */
  detail: string;
  /**
   * 这一条是谁决定调的（S5）：
   *   'model' = 模型提议并通过闸门；
   *   'plan'  = 代码的确定性计划补上来的。
   * 上屏时必须能区分——否则"模型自主决策"就成了无法核实的宣传语。
   */
  by: string;
}

/** 工具执行结果 */
export interface ToolResult {
  ok: boolean;
  /** 一句话结论（成功也是这句话） */
  label: string;
  /** 细节（失败时为原因） */
  detail: string;
}

/** 工具运行所需的上下文（不含 RecommendConditions —— 五个工具都不需要它） */
export interface ToolContext {
  /** 只有读数据库的工具（fridge.read / history.query）需要它；纯工具不读 */
  context?: common.Context;
  /** 当前候选（可能为空） */
  candidates: AiDish[];
  /** 用户登记的食材 */
  ingredients: string[];
  hasNoIngredients: boolean;
}

/** 工具名（顺序即编排顺序） */
export const TOOL_NAMES: string[] = [
  'dish.search',
  'fridge.read',
  'cost.compare',
  'shopping.list',
  'history.query'
];

export class ToolRegistry {
  /**
   * dish.search —— 候选检索结果汇总。
   * 不重新检索（检索已在 RecommendService 完成），只把结果讲清楚，
   * 避免"同一个问题算两遍、两处结果不一致"。
   */
  static dishSearch(ctx: ToolContext): ToolResult {
    const n = ctx.candidates.length;
    if (n === 0) {
      return { ok: false, label: '没有找到符合条件的菜', detail: '候选为空，需要放宽条件' } as ToolResult;
    }
    return {
      ok: true,
      label: '筛出 ' + n.toString() + ' 道候选菜',
      detail: '忌口与预算已硬过滤'
    } as ToolResult;
  }

  /** fridge.read —— 读取用户登记的冰箱食材 */
  static async fridgeRead(ctx: ToolContext): Promise<ToolResult> {
    if (ctx.context === undefined) {
      return { ok: false, label: '缺少运行上下文，无法读取冰箱', detail: 'context 未传入' } as ToolResult;
    }
    if (ctx.hasNoIngredients) {
      return { ok: true, label: '你标记了家里没有食材，跳过库存比对', detail: '' } as ToolResult;
    }
    const fridges = await DbService.getAllFridges(ctx.context as common.Context);
    if (fridges.length === 0) {
      // 读到了但列表为空：这是有效结论，不是工具失败（失败会让整体误判为 degraded）
      return { ok: true, label: '你还没有登记冰箱，按"没有食材"处理', detail: '冰箱列表为空' } as ToolResult;
    }
    let total = 0;
    for (const f of fridges) {
      const list: string[] = f.ingredients || [];
      total += list.length;
    }
    return {
      ok: true,
      label: '已读取 ' + fridges.length.toString() + ' 个冰箱、共 ' + total.toString() + ' 样食材',
      detail: fridges[0].name
    } as ToolResult;
  }

  /** cost.compare —— 自做 vs 外卖的成本差（纯计算，可单测） */
  static costCompare(ctx: ToolContext): ToolResult {
    const list = ctx.candidates;
    if (list.length === 0) {
      return { ok: false, label: '没有候选，无法比较成本', detail: '候选为空' } as ToolResult;
    }
    let cook = 0;
    let delivery = 0;
    for (const d of list) {
      cook += d.cookCost;
      delivery += d.deliveryCost;
    }
    const save = delivery - cook;
    if (save <= 0) {
      return {
        ok: true,
        label: '这几道菜自己做与外买价格接近（¥' + cook.toString() + ' vs ¥' + delivery.toString() + '）',
        detail: ''
      } as ToolResult;
    }
    return {
      ok: true,
      label: '这几道菜自己做共 ¥' + cook.toString() + '，点外卖 ¥' + delivery.toString() +
        '，可省 ¥' + save.toString(),
      detail: '按菜品库估算价格计算'
    } as ToolResult;
  }

  /** shopping.list —— 只买缺的（纯计算，可单测） */
  static shoppingList(ctx: ToolContext): ToolResult {
    const list = ctx.candidates;
    if (list.length === 0) {
      return { ok: false, label: '没有候选，无法生成采购清单', detail: '候选为空' } as ToolResult;
    }
    const owned: string[] = ctx.hasNoIngredients ? [] : ctx.ingredients;
    const need: string[] = [];
    for (const d of list) {
      const req: string[] = d.requiredIngredients || [];
      for (const item of req) {
        if (owned.indexOf(item) >= 0) {
          continue;
        }
        if (need.indexOf(item) >= 0) {
          continue;
        }
        need.push(item);
      }
    }
    if (need.length === 0) {
      return { ok: true, label: '所需食材家里都有，不需要再买', detail: '' } as ToolResult;
    }
    const head = need.slice(0, 3).join('、');
    const more = need.length > 3 ? ' 等 ' + need.length.toString() + ' 样' : '';
    return { ok: true, label: '只差 ' + head + more, detail: need.join('、') } as ToolResult;
  }

  /** history.query —— 最近决策记录，用于"你常点/常做"的说明 */
  static async historyQuery(ctx: ToolContext): Promise<ToolResult> {
    if (ctx.context === undefined) {
      return { ok: false, label: '缺少运行上下文，无法查询历史', detail: 'context 未传入' } as ToolResult;
    }
    const records: DecisionRecord[] = await DbService.getRecentDecisions(ctx.context as common.Context, 5);
    if (records.length === 0) {
      return { ok: true, label: '还没有历史决策记录（这是第一次）', detail: '' } as ToolResult;
    }
    const catCount: Map<string, number> = new Map();
    for (const r of records) {
      const cur: number = catCount.get(r.categoryName) === undefined ? 0 : (catCount.get(r.categoryName) as number);
      catCount.set(r.categoryName, cur + 1);
    }
    let topName = '';
    let topCount = 0;
    catCount.forEach((v: number, k: string) => {
      if (v > topCount) {
        topCount = v;
        topName = k;
      }
    });
    return {
      ok: true,
      label: '最近 ' + records.length.toString() + ' 次决策里，' + topName + ' 出现 ' + topCount.toString() + ' 次',
      detail: topName
    } as ToolResult;
  }

  /** 按名字执行（编排器用；未知工具名视为失败，不静默） */
  static async run(name: string, ctx: ToolContext): Promise<ToolResult> {
    if (name === 'dish.search') {
      return ToolRegistry.dishSearch(ctx);
    }
    if (name === 'fridge.read') {
      return await ToolRegistry.fridgeRead(ctx);
    }
    if (name === 'cost.compare') {
      return ToolRegistry.costCompare(ctx);
    }
    if (name === 'shopping.list') {
      return ToolRegistry.shoppingList(ctx);
    }
    if (name === 'history.query') {
      return await ToolRegistry.historyQuery(ctx);
    }
    Logger.warn('ToolRegistry: 未知工具 ' + name);
    return { ok: false, label: '未知工具：' + name, detail: 'registry 里没有这个工具' } as ToolResult;
  }
}
