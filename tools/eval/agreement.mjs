/**
 * 一致性检验（agreement）：主标注者的 gold set vs 第二位标注者的盲标
 *
 * 为什么需要单独一个脚本
 * ----------------------
 * 两个人写菜名的方式不一样：主标注者用库内菜名，第二位标注者有 70% 写的是
 * "做法描述"（如"开水烫青菜蘸生抽""预制酱香牛腩（加热）"）。
 * 直接把两串字符串求交集，得到的是"用词一致率"，不是"判断一致率"——那个数字
 * 会低到 3%，但它只说明大家在用不同粒度的词说同一件事。
 *
 * 因此本脚本分三档统计：
 *   exact     同名命中
 *   confirmed 语义确定（同义说法，如 蒸水蛋 = 鸡蛋羹）
 *   uncertain 近似（主料或做法有差异）——单列，不混进主结论
 *
 * 用法
 * ----
 *   node tools/eval/agreement.mjs
 */
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));

const gold = JSON.parse(readFileSync(join(HERE, 'goldset.json'), 'utf8'));
const a2 = JSON.parse(readFileSync(join(HERE, 'agreement-s02.json'), 'utf8'));
const goldById = new Map(gold.goldset.map(g => [g.id, g]));

const total = { answers: 0, mapped: 0, unmapped: 0, hitExact: 0, hitConfirmed: 0, hitUncertain: 0 };
const perScenario = [];
const gaps = [];

for (const item of a2.items) {
  const g = goldById.get(item.id);
  const picks = new Set(g ? g.picks : []);
  const s = { id: item.id, hitExact: 0, hitConfirmed: 0, hitUncertain: 0, miss: 0, unmapped: 0 };

  for (const a of item.answers) {
    total.answers++;
    if (a.confidence === 'none' || !a.mapped) {
      total.unmapped++;
      s.unmapped++;
      gaps.push({ id: item.id, raw: a.raw, note: a.note });
      continue;
    }
    total.mapped++;
    if (!picks.has(a.mapped)) {
      s.miss++;
      continue;
    }
    if (a.confidence === 'exact') {
      s.hitExact++;
      total.hitExact++;
    } else if (a.confidence === 'confirmed') {
      s.hitConfirmed++;
      total.hitConfirmed++;
    } else {
      s.hitUncertain++;
      total.hitUncertain++;
    }
  }
  s.hitConfirmedTotal = s.hitExact + s.hitConfirmed;
  s.hitAll = s.hitExact + s.hitConfirmed + s.hitUncertain;
  perScenario.push(s);
}

const n = perScenario.length;
const sceneAtLeast1Confirmed = perScenario.filter(s => s.hitConfirmedTotal > 0).length;
const sceneAtLeast1All = perScenario.filter(s => s.hitAll > 0).length;
const pct = (a, b) => (b === 0 ? 0 : Math.round((a / b) * 1000) / 10);

console.log('=== A2 独立性检验：主标注 vs 盲标 #2 ===');
console.log(`场景 ${n} 个 ｜ 盲标答案 ${total.answers} 条｜ 其中能映射到库内菜名 ${total.mapped} 条，库内无对应 ${total.unmapped} 条`);
console.log('');
console.log('【命中 gold set（按答案条数）】');
console.log(`  严格同名命中      : ${total.hitExact}/${total.answers}（${pct(total.hitExact, total.answers)}%）`);
console.log(`  + 语义确定命中    : ${total.hitExact + total.hitConfirmed}/${total.answers}（${pct(total.hitExact + total.hitConfirmed, total.answers)}%）　← 主口径`);
console.log(`  + 近似映射命中    : ${total.hitExact + total.hitConfirmed + total.hitUncertain}/${total.answers}（${pct(total.hitExact + total.hitConfirmed + total.hitUncertain, total.answers)}%）`);
console.log('');
console.log('【按场景】');
console.log(`  至少 1 道语义命中 : ${sceneAtLeast1Confirmed}/${n}（${pct(sceneAtLeast1Confirmed, n)}%）　← 主口径`);
console.log(`  含近似映射后      : ${sceneAtLeast1All}/${n}（${pct(sceneAtLeast1All, n)}%）`);
console.log('');
console.log('【逐场景明细】（确定命中 / 近似命中 / 映射到库但非 gold / 库内无对应）');
for (const s of perScenario) {
  console.log(`  ${s.id}  ${s.hitConfirmedTotal} / ${s.hitUncertain} / ${s.miss} / ${s.unmapped}`);
}
console.log('');
console.log(`【用户表征粒度】${total.unmapped}/${total.answers}（${pct(total.unmapped, total.answers)}%）的答案在 498 道库里没有对应：`);
for (const g of gaps) console.log(`  - ${g.id}「${g.raw}」→ ${g.note}`);

console.log('');
console.log('=== 写进技术文档的一句话（草稿） ===');
console.log(
  `两位独立标注者对 10 个场景、30 条答案的严格同名重合率为 ${pct(total.hitExact, total.answers)}%，语义映射后为 ${pct(total.hitExact + total.hitConfirmed, total.answers)}%（场景级 ${pct(sceneAtLeast1Confirmed, n)}%）；` +
  `另有 ${pct(total.unmapped, total.answers)}% 的答案在 498 道菜品库中找不到对应（如"番茄炒蛋""预制酱香牛腩"），说明差异主要来自"用户用做法描述菜品、菜品库用菜名组织"的粒度差，而非判断分歧。`
);

