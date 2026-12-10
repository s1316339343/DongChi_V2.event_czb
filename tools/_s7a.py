#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S7 第 1 步：让评测支持"无人工标注场景"。

为什么必须改：新增的 20 条真实用户条件场景没有人工 gold，如果直接进 goldset 并留空 picks，
run.mjs 会把它们按 recall=0 计入均值，**凭空压低 recall**——那不是数据变差，是口径错了。
所以改成：recall 只在"有 picks"的场景上算，并单独报出样本数 n_recall。
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'tools/eval/run.mjs'
t = io.open(P, encoding='utf-8').read()
n = 0


def rep(old, new, name):
    global t, n
    if old not in t:
        raise SystemExit('未命中：' + name)
    t = t.replace(old, new, 1)
    n += 1
    print('  ok: ' + name)


# 1) recall 只在有 gold 的场景上平均
rep("""    recall: rs.reduce((s, r) => s + r.recall, 0) / rs.length,""",
    """    // S7：只在"有人工标注"的场景上算 recall。没有 gold 的场景仍参与
    // 覆盖率/违反率/幻觉率/形态数/延迟，但不参与 recall —— 否则等于用 0 分拉低均值。
    recall: (() => {
      const withGold = rs.filter(r => r.goldTotal > 0);
      return withGold.length === 0 ? 0 : withGold.reduce((s, r) => s + r.recall, 0) / withGold.length;
    })(),
    recallN: rs.filter(r => r.goldTotal > 0).length,""",
    'recall 只在有 gold 的场景上平均')

# 2) 行级：把 goldTotal 带进 rows（供上面使用）
rep("""    recall: gold.length === 0 ? 0 : hits / gold.length,""",
    """    recall: gold.length === 0 ? 0 : hits / gold.length,
    goldTotal: gold.length,""",
    '行级带 goldTotal')

# 3) 表头与行输出里标注样本数（保持表格列数不变，仅改列名并加脚注）
rep("""    summary.push('| 方案 | 解析成功率 | recall@3 均值 |""",
    """    summary.push('| 方案 | 解析成功率 | recall@3 均值（n=有标注场景） |""",
    '表头注明 n')

# 4) 汇总里报出 recall 的样本数
rep("""  summary.push('');
  summary.push('## 自动结论');""",
    """  summary.push('');
  if (agg.rule) {
    summary.push(`> recall@3 只在**有人工标注**的 ${agg.rule.recallN} 个场景上统计；` +
      `其余 ${scenarios.length - agg.rule.recallN} 个场景（真实用户条件）无人工 gold，` +
      `只参与硬约束违反率、幻觉率、形态数与延迟，**不参与 recall**。`);
    summary.push('');
  }
  summary.push('## 自动结论');""",
    '汇总注明 recall 样本数')

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)
print('共 %d 处' % n)
