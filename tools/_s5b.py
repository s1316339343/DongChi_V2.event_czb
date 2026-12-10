#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S5 第 2 步：模型提议工具调用（CloudAiService）+ 编排接入（RecommendService/Orchestrator）。"""
import io

n = 0


def patch(path, pairs):
    global n
    t = io.open(path, encoding='utf-8').read()
    for old, new, name in pairs:
        if old not in t:
            raise SystemExit('未命中 %s :: %s' % (path, name))
        t = t.replace(old, new, 1)
        n += 1
        print('  %s : %s' % (path.split('/')[-1], name))
    io.open(path, 'w', encoding='utf-8', newline='\n').write(t)


# ---------------- 1) CloudAiService：提议工具调用 ----------------
CAI = 'entry/src/main/ets/service/CloudAiService.ets'
t = io.open(CAI, encoding='utf-8').read()
if "from './ToolCallGate'" not in t:
    anchor = "import { AiHttpClient } from './AiHttpClient';"
    if anchor not in t:
        raise SystemExit('未命中 CloudAiService import 锚点')
    t = t.replace(anchor, anchor +
                  "\nimport { extractToolCalls, gateToolCalls, ToolCallDecision, ToolCallRequest } from './ToolCallGate';"
                  "\nimport { ToolContext } from './ToolRegistry';", 1)
    io.open(CAI, 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  CloudAiService.ets : 补 import')

patch(CAI, [(
    '''  private static buildSystemPrompt(): string {''',
    '''  /**
   * 让模型**自己决定**这一轮要调哪几个工具（S5）。
   *
   * 与 rerankCandidates 的关系
   * ------------------------
   * 两者是同一轮决策的两个产物：先问"你要查什么"（本方法），再问"这几道菜怎么排"（rerank）。
   * 分开调用而不是塞进一个 prompt，理由是**可判性**：
   * 工具提议只输出 3 行 JSON，闸门能逐条裁决；混进排序结果里就没法分开了。
   *
   * 失败一律返回空数组，绝不抛给调用方——没有提议时编排层走确定性计划，
   * 功能不降级，只是少了"模型自主"这一层。
   */
  static async proposeToolCalls(
    conditions: RecommendConditions,
    ingredients: string[],
    hasNoIngredients: boolean,
    candidateCount: number
  ): Promise<ToolCallDecision[]> {
    try {
      const apiKey = await CloudAiService.getApiKey();
      if (apiKey.trim() === '') {
        return [];
      }
      const model = await CloudAiService.getModel();
      const systemPrompt = CloudAiService.buildToolPlanPrompt();
      const userPrompt = CloudAiService.buildToolPlanUserPrompt(
        conditions, ingredients, hasNoIngredients, candidateCount);
      // 上限给 200 token：这条请求只需要 3 行 JSON，给多了只会让它开始解释
      const raw: string = await AiHttpClient.callChat(apiKey, model, systemPrompt, userPrompt, 200, 0.1);
      const requests: ToolCallRequest[] = extractToolCalls(raw);
      if (requests.length === 0) {
        Logger.info('CloudAiService: 模型未提议任何工具调用');
        return [];
      }
      const gateCtx: ToolContext = {
        candidates: [],
        ingredients: ingredients,
        hasNoIngredients: hasNoIngredients
      } as ToolContext;
      const decisions: ToolCallDecision[] = gateToolCalls(requests, gateCtx);
      let accepted = 0;
      for (const d of decisions) {
        if (d.accepted) {
          accepted++;
        } else {
          Logger.warn('CloudAiService: 工具提议被拒 - ' + d.tool + '：' + d.rejectReason);
        }
      }
      Logger.info('CloudAiService: 模型提议 ' + decisions.length.toString() +
        ' 个工具，通过 ' + accepted.toString() + ' 个');
      return decisions;
    } catch (err) {
      // 工具提议失败不影响主链路：编排层会退回确定性计划
      Logger.warn('CloudAiService: 工具提议失败 ' +
        (err instanceof Error ? err.message : JSON.stringify(err)));
      return [];
    }
  }

  private static buildToolPlanPrompt(): string {
    return '你是「懂吃」App 的决策助手，现在**只做一件事**：判断为了给出更贴合的建议，需要先查哪几样信息。\\n\\n' +
      '你可以调用的工具（工具名必须原样使用）：\\n' +
      '1. dish.search —— 汇总本地已筛出的候选菜（恒有用，可省）\\n' +
      '2. fridge.read —— 读取用户登记过的冰箱食材（用户说没食材时不要调用）\\n' +
      '3. cost.compare —— 比较自己做与点外卖的花费（没有候选时无意义）\\n' +
      '4. shopping.list —— 列出还缺哪几样食材（没有候选时无意义）\\n' +
      '5. history.query —— 查最近几次决策记录（判断是不是第一次、口味是否反复）\\n\\n' +
      '规则：\\n' +
      '- 最多选 3 个，只选**这一轮真的需要**的；不确定就不选。\\n' +
      '- 工具**不接受任何参数**，不要输出 args 字段。\\n' +
      '- reason 不超过 20 个字，说明为什么要查它。\\n' +
      '- 只输出 JSON，不要解释、不要 markdown 代码块。\\n\\n' +
      '输出格式：{"tool_calls":[{"tool":"history.query","reason":"判断是不是第一次用"}]}';
  }

  private static buildToolPlanUserPrompt(
    conditions: RecommendConditions,
    ingredients: string[],
    hasNoIngredients: boolean,
    candidateCount: number
  ): string {
    const lines: string[] = [];
    lines.push('【当前情况】');
    lines.push('- 口味方向：' + conditions.categoryName);
    lines.push('- 可用时间：' + conditions.timeLabel);
    lines.push('- 预算：' + conditions.budgetLabel);
    lines.push('- 已筛出的候选菜数量：' + candidateCount.toString() + ' 道');
    if (hasNoIngredients) {
      lines.push('- 冰箱食材：用户已说明家里没有食材');
    } else if (ingredients.length === 0) {
      lines.push('- 冰箱食材：用户未登记');
    } else {
      lines.push('- 冰箱食材：' + ingredients.join('、'));
    }
    lines.push('');
    lines.push('请输出 tool_calls。');
    return lines.join('\\n');
  }

  private static buildSystemPrompt(): string {''',
    'proposeToolCalls + 两个 prompt'
)])

# ---------------- 2) Orchestrator：把被拒理由也带出去 ----------------
P2 = 'entry/src/main/ets/service/ToolOrchestrator.ets'
patch(P2, [(
    '''    /** 本轮有几条是模型提议并通过闸门的（0 表示纯计划执行） */
    modelCalls?: number;''',
    '''    /** 本轮有几条是模型提议并通过闸门的（0 表示纯计划执行） */
    modelCalls?: number;
    /** 被闸门拒绝的提议（形如「fridge.read：用户已说明没有食材」），供 UI 如实展示 */
    rejectNotes?: string[];''',
    'OrchestrationResult 增加 rejectNotes'
), (
    '''      return await ToolOrchestrator.runSteps(modelTools.concat(rest), modelTools, ctx);''',
    '''      const rejects: string[] = [];
      for (const d of proposed) {
        if (!d.accepted) {
          rejects.push(d.tool + '：' + d.rejectReason);
        }
      }
      const result = await ToolOrchestrator.runSteps(modelTools.concat(rest), modelTools, ctx);
      result.rejectNotes = rejects;
      return result;''',
    'runWithProposal 带出拒绝理由'
)])

# ---------------- 3) RecommendService：接入提议 ----------------
RS = 'entry/src/main/ets/service/RecommendService.ets'
patch(RS, [(
    '''      const ctx: ToolContext = {
        context: context,
        candidates: candidates,
        ingredients: ingredients,
        hasNoIngredients: hasNoIngredients
      } as ToolContext;
      return await ToolOrchestrator.run(ctx);''',
    '''      const ctx: ToolContext = {
        context: context,
        candidates: candidates,
        ingredients: ingredients,
        hasNoIngredients: hasNoIngredients
      } as ToolContext;
      // S5：先问模型"这一轮要查什么"，闸门裁决后执行；没有提议（或 AI 未配置）时
      // 自动退回确定性计划——所以这条路径**永远不会因为 AI 而少做检查**。
      let proposal: ToolCallDecision[] = [];
      try {
        proposal = await CloudAiService.proposeToolCalls(
          conditions, ingredients, hasNoIngredients, candidates.length);
      } catch (err) {
        Logger.warn('RecommendService: 工具提议异常，走确定性计划 ' +
          (err instanceof Error ? err.message : JSON.stringify(err)));
        proposal = [];
      }
      return await ToolOrchestrator.runWithProposal(proposal, ctx);''',
    'runToolPass 接入提议'
)])

print('共 %d 处' % n)
