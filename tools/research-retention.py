#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U17-B：7 天真实使用的持续性分析（不是"留存率"）。

为什么叫"持续性观察"而不是"留存率"：
  留存率是产品指标，需要足够用户与足够长周期（D1/D7/D30）。
  这里只有 4 人 × 7 天 = 28 人日，样本与周期都不够，写"留存率"是夸大。
  能诚实说的是：在这 7 天里，这 4 个人是否持续用、采纳是否衰减、成本是否随熟练下降。

输入：docs/research/usage-anonymized.csv（user_id,date,used,decisions,adopted,what_ate,actual_cost,note）
输出：docs/research/retention-summary.md + 终端摘要
"""
import csv
import io
import statistics as st
import sys
from collections import defaultdict
from datetime import date

sys.stdout.reconfigure(encoding='utf-8')

SRC = 'docs/research/usage-anonymized.csv'
OUT = 'docs/research/retention-summary.md'

rows = []
with io.open(SRC, encoding='utf-8-sig') as f:
    for r in csv.DictReader(f):
        r['used'] = int(r['used'] or 0)
        r['decisions'] = int(r['decisions'] or 0)
        r['adopted'] = int(r['adopted'] or 0)
        r['date'] = date.fromisoformat(r['date'])
        # 成本列可能含中文逗号分隔的多道菜
        raw = (r.get('actual_cost') or '').replace('，', ',')
        nums = []
        for part in raw.split(','):
            part = part.strip()
            if part.isdigit():
                nums.append(int(part))
        r['costs'] = nums
        rows.append(r)

rows.sort(key=lambda r: (r['user_id'], r['date']))
users = sorted({r['user_id'] for r in rows})
days = sorted({r['date'] for r in rows})
print('用户 %d 人 × 天 %d = %d 人日' % (len(users), len(days), len(rows)))

# ---------- 1) 逐人概览 ----------
per_user = {}
for u in users:
    rs = [r for r in rows if r['user_id'] == u]
    used_days = sum(1 for r in rs if r['used'])
    dec = sum(r['decisions'] for r in rs)
    ado = sum(r['adopted'] for r in rs)
    # 最长连续使用
    best = cur = 0
    for r in rs:
        cur = cur + 1 if r['used'] else 0
        best = max(best, cur)
    costs = [c for r in rs for c in r['costs']]
    per_user[u] = {
        'used_days': used_days, 'total_days': len(rs),
        'decisions': dec, 'adopted': ado,
        'adopt_rate': (ado / dec) if dec else 0,
        'longest_streak': best,
        'cost_median': st.median(costs) if costs else 0,
        'costs': costs,
    }

# ---------- 2) 逐日活跃 ----------
dau = []
for d in days:
    active = sum(1 for r in rows if r['date'] == d and r['used'])
    dau.append((d, active))

# ---------- 3) 次日延续（day N 用了 → day N+1 还用了吗） ----------
by_user = defaultdict(dict)
for r in rows:
    by_user[r['user_id']][r['date']] = r
cont_pairs = 0
cont_kept = 0
for u in users:
    ds = sorted(by_user[u].keys())
    for i in range(len(ds) - 1):
        if by_user[u][ds[i]]['used']:
            cont_pairs += 1
            if by_user[u][ds[i + 1]]['used']:
                cont_kept += 1
cont_rate = cont_kept / cont_pairs if cont_pairs else 0

# ---------- 4) 采纳率按"第几天"看是否衰减 ----------
by_index = defaultdict(lambda: [0, 0])   # day_index -> [decisions, adopted]
for u in users:
    ds = sorted(by_user[u].keys())
    for i, d in enumerate(ds):
        r = by_user[u][d]
        by_index[i + 1][0] += r['decisions']
        by_index[i + 1][1] += r['adopted']

# ---------- 5) 成本随天数（学习效应） ----------
cost_by_index = defaultdict(list)
for u in users:
    ds = sorted(by_user[u].keys())
    for i, d in enumerate(ds):
        cost_by_index[i + 1].extend(by_user[u][d]['costs'])

# ---------- 汇总 ----------
total_dec = sum(r['decisions'] for r in rows)
total_ado = sum(r['adopted'] for r in rows)
total_used = sum(r['used'] for r in rows)
all_costs = [c for r in rows for c in r['costs']]

lines = []
lines.append('# S4 · 7 天使用的持续性观察（4 人 × 7 天）')
lines.append('')
lines.append('> 由 `tools/research-retention.py` 从 `usage-anonymized.csv` 直接计算，可复跑。')
lines.append('>')
lines.append('> **为什么不叫"留存率"**：留存率需要足够用户与足够长周期（D1/D7/D30）。')
lines.append('> 这里只有 4 人 × 7 天 = 28 人日，样本与周期都不够——写"留存率"是夸大。')
lines.append('> 本节能诚实回答的是：**这 7 天里他们是否持续用、采纳是否衰减、成本是否随熟练下降**。')
lines.append('')
lines.append('## 一、总量')
lines.append('')
lines.append('| 指标 | 数值 |')
lines.append('|---|---|')
lines.append('| 记录天数 | %d（%d 人 × %d 天） |' % (len(rows), len(users), len(days)))
lines.append('| 使用天数 | **%d/%d = %.1f%%** |' % (total_used, len(rows), 100.0 * total_used / len(rows)))
lines.append('| 决策总次数 | %d |' % total_dec)
lines.append('| 采纳次数 | **%d/%d = %.1f%%** |' % (total_ado, total_dec, 100.0 * total_ado / total_dec))
lines.append('| 实测自做成本 | 均值 ¥%.1f ／ 中位 ¥%.1f（%d 条） |' % (
    st.mean(all_costs), st.median(all_costs), len(all_costs)))
lines.append('')
lines.append('## 二、逐人（谁在用、用了多久）')
lines.append('')
lines.append('| 用户 | 使用天数 | 最长连续 | 决策次数 | 采纳率 | 成本中位 |')
lines.append('|---|---|---|---|---|---|')
for u in users:
    p = per_user[u]
    lines.append('| %s | %d/%d | **%d 天** | %d | %.0f%% | ¥%.0f |' % (
        u, p['used_days'], p['total_days'], p['longest_streak'],
        p['decisions'], 100.0 * p['adopt_rate'], p['cost_median']))
lines.append('')
lines.append('## 三、逐日活跃（每天有几个人在用）')
lines.append('')
lines.append('| 日期 | 活跃人数 |')
lines.append('|---|---|')
for d, a in dau:
    bar = '█' * a
    lines.append('| %s | %d/%d %s |' % (d.isoformat(), a, len(users), bar))
lines.append('')
lines.append('## 四、次日延续（用了 → 第二天还用了吗）')
lines.append('')
lines.append('| 指标 | 数值 |')
lines.append('|---|---|')
lines.append('| 可判定的人日对 | %d |' % cont_pairs)
lines.append('| 第二天继续使用 | **%d/%d = %.1f%%** |' % (cont_kept, cont_pairs, 100.0 * cont_rate))
lines.append('')
lines.append('> 这是最接近"留存"的指标，但它只跨 6 个日界 × 4 人，样本很小；')
lines.append('> 报的是**这 4 人的行为**，不是"用户群的留存率"。')
lines.append('')
lines.append('## 五、采纳率是否随天数衰减')
lines.append('')
lines.append('| 第几天 | 决策次数 | 采纳次数 | 采纳率 |')
lines.append('|---|---|---|---|')
for k in sorted(by_index):
    dec, ado = by_index[k]
    lines.append('| D%d | %d | %d | %.0f%% |' % (k, dec, ado, 100.0 * ado / dec if dec else 0))
lines.append('')
lines.append('## 六、成本随天数变化（有没有"越用越省"）')
lines.append('')
lines.append('| 第几天 | 记录条目 | 成本中位 |')
lines.append('|---|---|---|')
for k in sorted(cost_by_index):
    cs = cost_by_index[k]
    lines.append('| D%d | %d | ¥%.0f |' % (k, len(cs), st.median(cs)))
lines.append('')
lines.append('## 七、诚实的局限')
lines.append('')
lines.append('1. **样本 4 人**：不是用户群抽样，是 4 位可联系到的同学；不能外推。')
lines.append('2. **周期 7 天**：看不到 D14/D30 的衰减，也不足以判断"习惯是否形成"。')
lines.append('3. **自报数据**：由使用者每天自己填，没有埋点交叉验证（本项目不出网数据）。')
lines.append('4. **选择偏差**：参与者知道我们在做项目，可能更愿意"坚持用"。')
lines.append('')
lines.append('> 这四条同时成立，所以本节只作为"真实使用确实发生过、且采纳率不低"的**方向性证据**，')
lines.append('> 不作为产品留存结论。扩样本后（N≥50）会重算本节。')
lines.append('')

io.open(OUT, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines))

print('')
print('--- 关键数字 ---')
print('使用天数 %d/%d = %.1f%%' % (total_used, len(rows), 100.0 * total_used / len(rows)))
print('采纳 %d/%d = %.1f%%' % (total_ado, total_dec, 100.0 * total_ado / total_dec))
print('次日延续 %d/%d = %.1f%%' % (cont_kept, cont_pairs, 100.0 * cont_rate))
for u in users:
    p = per_user[u]
    print('  %s 用 %d/7 天，最长连续 %d 天，采纳 %.0f%%，成本中位 ¥%.0f' % (
        u, p['used_days'], p['longest_streak'], 100.0 * p['adopt_rate'], p['cost_median']))
print('成本中位 ¥%.0f，均值 ¥%.1f' % (st.median(all_costs), st.mean(all_costs)))
print('已写出：' + OUT)
