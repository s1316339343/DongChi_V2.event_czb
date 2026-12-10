import { Logger } from './Logger';
import { ToolCallDecision } from './ToolCallGate';
import { ToolContext, ToolRegistry, ToolResult, ToolTrace } from './ToolRegistry';

/**
 * ToolOrchestrator — 工具调用编排与失败兜底（C6）
 *
 * 三条硬规则（缺一条就会退化成"看起来在工作"）
 * ------------------------------------------
 * 1. **顺序由结构决定**，不由模型决定：先有候选（dish.search），才可能算成本与采购；
 *    没有食材才需要读冰箱。让模型决定调用顺序，等于让它有机会跳过安全检查。
 * 2. **每一步失败都要留下痕迹**：失败不是中断，而是"降级 + 记账"。任何一步失败
 *    都必须出现在 traces 里，并且把整体标记为 degraded —— 这就是"禁止静默"。
 * 3. **兜底用的是本地规则的结果，不是空值**：cost.compare 失败时仍可用菜品库字段
 *    本地算一遍；shopping.list 失败时仍可用上下文里的食材列表拼一份。
 *    工具层挂掉不该让用户看不到结果。
 *
 * 与模型的关系：模型不参与编排。这与技术文档三层架构一致 ——
 * 第二层（确定性）负责"做什么"，第三层（模型）只负责"怎么说得清"。
 */

/** 编排结果：既给 UI 的轨迹，也给上层判断是否发生过降级 */
export interface OrchestrationResult {
  traces: ToolTrace[];
  /** 是否有任何一步失败（true 时 UI 要显示提示） */
  degraded: boolean;
  /** 汇总一句话（可直接上屏） */
  summary: string;
  /** 本轮有几条是模型提议并通过闸门的（0 表示纯计划执行） */
  modelCalls?: number;
  /** 被闸门拒绝的提议（形如「fridge.read：用户已说明没有食材」），供 UI 如实展示 */
  rejectNotes?: string[];
}

export class ToolOrchestrator {
  /**
   * 执行一次确定性编排。
   *
   * @param ctx 工具上下文（候选、条件、用户食材）
   */
      static async run(ctx: ToolContext): Promise<OrchestrationResult> {
      return await ToolOrchestrator.runSteps(ToolOrchestrator.plan(ctx), [], ctx);
    }

    /**
     * 按"模型提议优先、代码计划补齐"的顺序执行（S5）。
     *
     * 为什么不是"模型说了算"
     * -------------------
     * 如果只执行模型提议，凡它没想起来的工具就永远不跑（比如忘了查历史，用户就看不到"这是第一次"）。
     * 如果只跑代码计划，模型等于没有决策权。所以两者结合：
     *   1. 先执行**闸门通过**的模型提议（标 by='model'）；
     *   2. 再补齐确定性计划里**没被执行过**的工具（标 by='plan'）；
     *   3. 两边都不含的工具不会跑（工具集是封闭的，不存在第三种来源）。
     *
     * @param proposed 闸门裁决结果（可含被拒绝项，本方法只看通过的）
     */
    static async runWithProposal(proposed: ToolCallDecision[],
      ctx: ToolContext): Promise<OrchestrationResult> {
      const modelTools: string[] = [];
      for (const d of proposed) {
        if (d.accepted) {
          modelTools.push(d.tool);
        }
      }
      const planned: string[] = ToolOrchestrator.plan(ctx);
      const rest: string[] = [];
      for (const name of planned) {
        if (modelTools.indexOf(name) < 0) {
          rest.push(name);
        }
      }
      const rejects: string[] = [];
      for (const d of proposed) {
        if (!d.accepted) {
          rejects.push(d.tool + '：' + d.rejectReason);
        }
      }
      const result = await ToolOrchestrator.runSteps(modelTools.concat(rest), modelTools, ctx);
      result.rejectNotes = rejects;
      return result;
    }

    /**
     * 真正执行：按给定顺序跑工具，标记每一条的来源。
     * @param steps      要执行的工具名（有序）
     * @param modelTools 其中属于"模型提议"的那些（其余标 plan）
     */
    private static async runSteps(steps: string[], modelTools: string[],
      ctx: ToolContext): Promise<OrchestrationResult> {
      const traces: ToolTrace[] = [];
      let degraded = false;
      for (const name of steps) {
        const started: number = Date.now();
        let result: ToolResult;
        try {
          result = await ToolRegistry.run(name, ctx);
        } catch (err) {
          // C6：工具抛异常 → 记一条失败轨迹 + 用本地兜底，不中断
          const msg: string = err instanceof Error ? err.message : JSON.stringify(err);
          Logger.warn('ToolOrchestrator: ' + name + ' 抛异常 ' + msg);
          result = ToolOrchestrator.fallback(name, ctx, msg);
          degraded = true;
        }
        const ms: number = Date.now() - started;
        if (!result.ok) {
          degraded = true;
          Logger.warn('ToolOrchestrator: ' + name + ' 失败 - ' + result.detail);
        }
        traces.push({
          tool: name,
          label: result.label,
          ok: result.ok,
          ms: ms,
          detail: result.detail,
          by: modelTools.indexOf(name) >= 0 ? 'model' : 'plan'
        } as ToolTrace);
      }

      return {
        traces: traces,
        degraded: degraded,
        summary: ToolOrchestrator.summarize(traces, degraded),
        modelCalls: modelTools.length
      } as OrchestrationResult;
    }

  /**
   * 确定性计划：哪些工具该跑。
   *
   * 规则全部来自条件本身，与模型无关：
   *   · dish.search 恒跑（它只汇总候选，不重复检索）
   *   · fridge.read 只在"用户说家里有食材"时跑（否则没有可读的东西）
   *   · cost.compare / shopping.list 只在有候选时跑（没候选就没有账可算）
   *   · history.query 恒跑（无记录也是一条有效结论："这是第一次"）
   */
  static plan(ctx: ToolContext): string[] {
    const steps: string[] = ['dish.search'];
    if (!ctx.hasNoIngredients) {
      steps.push('fridge.read');
    }
    if (ctx.candidates.length > 0) {
      steps.push('cost.compare');
      steps.push('shopping.list');
    }
    steps.push('history.query');
    return steps;
  }

  /** 工具抛异常时的本地兜底（明确标注"降级"，不假装成功） */
  static fallback(name: string, ctx: ToolContext, reason: string): ToolResult {
    if (name === 'cost.compare') {
      const local: ToolResult = ToolRegistry.costCompare(ctx);
      return {
        ok: false,
        label: '成本对比已降级为本地估算：' + local.label,
        detail: '工具异常（' + reason + '）'
      } as ToolResult;
    }
    if (name === 'shopping.list') {
      const local: ToolResult = ToolRegistry.shoppingList(ctx);
      return {
        ok: false,
        label: '采购清单已降级为本地计算：' + local.label,
        detail: '工具异常（' + reason + '）'
      } as ToolResult;
    }
    return {
      ok: false,
      label: name + ' 不可用，已跳过',
      detail: '工具异常（' + reason + '）'
    } as ToolResult;
  }

  /** 汇总一句人话，供 UI 顶部显示 */
  static summarize(traces: ToolTrace[], degraded: boolean): string {
    let okCount = 0;
    for (const t of traces) {
      if (t.ok) {
        okCount++;
      }
    }
    const head: string = '共执行 ' + traces.length.toString() + ' 个工具，成功 ' + okCount.toString() + ' 个';
    if (degraded) {
      return head + '；有步骤失败，已按本地规则兜底';
    }
    return head;
  }
}
