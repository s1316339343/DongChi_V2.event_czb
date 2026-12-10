#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S5 第 2 步（续）：OrchestrationResult.rejectNotes + runWithProposal 带出拒绝理由 + RecommendService 接入。"""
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


# ---------------- Orchestrator：拒绝理由 ----------------
P2 = 'entry/src/main/ets/service/ToolOrchestrator.ets'
patch(P2, [(
    '''  /** 本轮有几条是模型提议并通过闸门的（0 表示纯计划执行） */
  modelCalls?: number;
}''',
    '''  /** 本轮有几条是模型提议并通过闸门的（0 表示纯计划执行） */
  modelCalls?: number;
  /** 被闸门拒绝的提议（形如「fridge.read：用户已说明没有食材」），供 UI 如实展示 */
  rejectNotes?: string[];
}''',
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

# ---------------- RecommendService：接入提议 ----------------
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

# 补 import（ToolCallDecision）
t = io.open(RS, encoding='utf-8').read()
if 'ToolCallDecision' not in t.split('\n')[0:40].__str__():
    anchor = "import { ToolOrchestrator, OrchestrationResult } from './ToolOrchestrator';"
    if anchor in t:
        t = t.replace(anchor, "import { ToolOrchestrator, OrchestrationResult } from './ToolOrchestrator';"
                              "\nimport { ToolCallDecision } from './ToolCallGate';", 1)
        io.open(RS, 'w', encoding='utf-8', newline='\n').write(t)
        n += 1
        print('  RecommendService.ets : 补 import ToolCallDecision')
    else:
        raise SystemExit('未命中 RecommendService 的 ToolOrchestrator import')

print('共 %d 处' % n)
