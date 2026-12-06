#!/usr/bin/env node
/**
 * cost-analysis.mjs — 用菜品库自己算"点外卖 vs 自己做"的成本差
 *
 * 为什么要有这个脚本
 * ------------------
 * D1/D2 的用户数据要靠问卷和任务测试，慢且样本小；而成本这件事，**菜品库自己就能算**，
 * 而且评委可以一条命令重跑、逐项核对。这是本项目里唯一"不需要外部数据源就能定量"的论据，
 * 所以必须做成脚本而不是写在文档里的一句话。
 *
 * 口径（全部写在输出里，评委可改参数重跑）
 * --------------------------------------
 *   · 每餐成本：'自己做' 取 cookCost，'点外卖' 取 deliveryCost —— 同一道菜的两种吃法
 *   · 餐数假设：工作日午餐 22 顿/月 + 晚餐 30 顿/月 = 52 顿/月（可在 CLI 改）
 *   · "全外卖" 与 "全自做" 是两个极端，真实用户介于两者之间；因此同时输出
 *     "每替换一餐能省多少"这个无需假设的指标
 *   · 价格来自菜品库的估算字段，不是平台实时价 —— 这是已知局限，必须写进输出
 *
 * 用法
 * ----
 *   node tools/cost-analysis.mjs                    # 控制台表格
 *   node tools/cost-analysis.mjs --markdown         # 输出 Markdown（可直接进文档）
 *   node tools/cost-analysis.mjs --lunch 22 --dinner 30 --outsource-ratio 0.5
 */
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadDishes, CATEGORY_NAMES } from './eval/lib/kitchen.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const LUNCH = Number(arg('lunch', '22'));
const DINNER = Number(arg('dinner', '30'));
const RATIO = Number(arg('outsource-ratio', '0.5')); // 现状里外卖占比
const MARKDOWN = process.argv.includes('--markdown');

const dishes = loadDishes();
const n = dishes.length;

// ---------- 1. 每餐均值 ----------
let sumCook = 0;
let sumDelivery = 0;
let cheaperSelf = 0;
let premiumSum = 0;
for (const d of dishes) {
  sumCook += d.cookCost;
  sumDelivery += d.deliveryCost;
  if (d.cookCost < d.deliveryCost) cheaperSelf++;
  premiumSum += d.deliveryCost - d.cookCost;
}
const avgCook = sumCook / n;
const avgDelivery = sumDelivery / n;
const avgPremium = premiumSum / n;

// ---------- 2. 按月/按年 ----------
const mealsPerMonth = LUNCH + DINNER;
const monthlyPremium = avgPremium * mealsPerMonth;
const yearlyPremium = monthlyPremium * 12;

// 现状 vs 优化：现状有 RATIO 比例是外卖；把这部分替换为自做能省多少
const switchedMeals = mealsPerMonth * RATIO;
const monthlySaving = avgPremium * switchedMeals;
const yearlySaving = monthlySaving * 12;

// ---------- 3. 分类视角（哪一类菜做起来最省） ----------
const byCat = CATEGORY_NAMES.map((name, idx) => {
  const list = dishes.filter(d => d.category === idx);
  if (list.length === 0) return null;
  const cook = list.reduce((s, d) => s + d.cookCost, 0) / list.length;
  const out = list.reduce((s, d) => s + d.deliveryCost, 0) / list.length;
  return { name, count: list.length, cook, out, premium: out - cook };
}).filter(Boolean);

// ---------- 4. 极端值 ----------
const sortedByPremium = [...dishes].sort((a, b) => (b.deliveryCost - b.cookCost) - (a.deliveryCost - a.cookCost));
const topPremium = sortedByPremium.slice(0, 5);
const cheapestSelf = [...dishes].sort((a, b) => a.cookCost - b.cookCost).slice(0, 5);

const r1 = v => Math.round(v * 10) / 10;
const r0 = v => Math.round(v);

if (MARKDOWN) {
  const lines = [];
  lines.push('# 成本量化：点外卖 vs 自己做');
  lines.push('');
  lines.push(`> 由 \`tools/cost-analysis.mjs\` 生成，可用一条命令重跑；所有口径写在下方"口径与局限"。`);
  lines.push(`> 数据源：菜品库 ${n} 道菜的 \`cookCost\`（自做成本）与 \`deliveryCost\`（外卖价）。`);
  lines.push('');
  lines.push('## 一、每餐均值');
  lines.push('');
  lines.push('| 口径 | 金额 |');
  lines.push('|---|---|');
  lines.push(`| 自己做一顿（${n} 道菜均值） | ¥${r1(avgCook)} |`);
  lines.push(`| 点外卖一顿（同一批菜） | ¥${r1(avgDelivery)} |`);
  lines.push(`| **每餐差（外卖 − 自做）** | **¥${r1(avgPremium)}** |`);
  lines.push(`| 自己做更便宜的比例 | ${cheaperSelf}/${n}（${r1(cheaperSelf / n * 100)}%） |`);
  lines.push('');
  lines.push('## 二、按月与按年');
  lines.push('');
  lines.push(`假设：${LUNCH} 顿午餐 + ${DINNER} 顿晚餐 = **${mealsPerMonth} 顿/月**。`);
  lines.push('');
  lines.push('| 场景 | 差额 |');
  lines.push('|---|---|');
  lines.push(`| 全部点外卖 vs 全部自做（每月） | ¥${r0(monthlyPremium)} |`);
  lines.push(`| 同上（每年） | ¥${r0(yearlyPremium)} |`);
  lines.push(`| 现状 ${r0(RATIO * 100)}% 是外卖 → 把这部分换成自做（每月） | ¥${r0(monthlySaving)} |`);
  lines.push(`| 同上（每年） | ¥${r0(yearlySaving)} |`);
  lines.push('');
  lines.push('## 三、分类差异（哪一类自己做最划算）');
  lines.push('');
  lines.push('| 口味分类 | 菜品数 | 自做均价 | 外卖均价 | 每餐差 |');
  lines.push('|---|---|---|---|---|');
  for (const c of byCat) {
    lines.push(`| ${c.name} | ${c.count} | ¥${r1(c.cook)} | ¥${r1(c.out)} | ¥${r1(c.premium)} |`);
  }
  lines.push('');
  lines.push('## 四、差得最多的 5 道菜');
  lines.push('');
  lines.push('| 菜名 | 自做 | 外卖 | 每餐差 |');
  lines.push('|---|---|---|---|');
  for (const d of topPremium) {
    lines.push(`| ${d.name} | ¥${d.cookCost} | ¥${d.deliveryCost} | ¥${d.deliveryCost - d.cookCost} |`);
  }
  lines.push('');
  lines.push('## 五、口径与局限（必须一起读）');
  lines.push('');
  lines.push('1. **价格是菜品库的估算字段**，不是外卖平台实时价或菜市场小票；差额反映的是**库内相对差价**，不是某个城市的真实物价。');
  lines.push('2. 自做成本只算食材，**不含水电气与时间成本**；外卖价不含配送费与包装费。因此真实差额会比这里小。');
  lines.push('3. "全外卖 vs 全自做"是两个极端；真正可信的是"**每替换一餐省 ¥' + r1(avgPremium) + '**"这个不需要额外假设的指标。');
  lines.push(`4. 餐数与外卖占比是**可配置假设**（当前 ${LUNCH}+${DINNER}、外卖占比 ${r0(RATIO * 100)}%），改参数即可重算：`);
  lines.push('');
  lines.push('```bash');
  lines.push('node tools/cost-analysis.mjs --lunch 22 --dinner 30 --outsource-ratio 0.5 --markdown');
  lines.push('```');
  lines.push('');
  lines.push('5. 与 D1 问卷的关系：问卷问的是**用户自报**的外卖月支出与自做频率，这里算的是**菜品库口径**的差价。');
  lines.push('   两者应当同向但不相等 —— 若问卷结果是"每月外卖 800 元"，而本表给出"全外卖 ¥' + r0(monthlyPremium + avgCook * mealsPerMonth) + '"，');
  lines.push('   说明问卷样本的外卖频次低于"全外卖"假设，这不是矛盾。');
  const md = lines.join('\n') + '\n';
  const out = join(ROOT, 'docs', 'research', 'cost-analysis.md');
  writeFileSync(out, md, 'utf8');
  console.log(md);
  console.log(`\n已写出 ${out}`);
} else {
  console.log(`菜品库 ${n} 道`);
  console.log(`  自做均价 ¥${r1(avgCook)} ｜ 外卖均价 ¥${r1(avgDelivery)} ｜ 每餐差 ¥${r1(avgPremium)}`);
  console.log(`  自做更便宜：${cheaperSelf}/${n}（${r1(cheaperSelf / n * 100)}%）`);
  console.log(`  ${mealsPerMonth} 顿/月：全外卖比全自做多花 ¥${r0(monthlyPremium)}/月，¥${r0(yearlyPremium)}/年`);
  console.log(`  现状 ${r0(RATIO * 100)}% 外卖 → 全换自做可省 ¥${r0(monthlySaving)}/月，¥${r0(yearlySaving)}/年`);
  console.log('');
  console.log('  分类（每餐差）：');
  for (const c of byCat) console.log(`    ${c.name}  ¥${r1(c.premium)}（自做 ¥${r1(c.cook)} / 外卖 ¥${r1(c.out)}）`);
  console.log('');
  console.log('  加 --markdown 可生成 docs/research/cost-analysis.md');
}
