import { Logger } from './Logger';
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
}

export class ToolOrchestrator {
  /**
   * 执行一次确定性编排。
   *
   * @param ctx 工具上下文（候选、条件、用户食材）
   */
  static async run(ctx: ToolContext): Promise<OrchestrationResult> {
    const traces: ToolTrace[] = [];
    let degraded = false;

    const steps: string[] = ToolOrchestrator.plan(ctx);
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
        detail: result.detail
      } as ToolTrace);
    }

    return {
      traces: traces,
      degraded: degraded,
      summary: ToolOrchestrator.summarize(traces, degraded)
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
