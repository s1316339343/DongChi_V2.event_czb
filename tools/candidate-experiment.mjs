// 离线实验：候选挑选策略对比（不发任何网络请求）
//
// 目标：把「候选覆盖率」（gold 有多少能进 12 道候选窗口）从 0.258 提上去。
// 覆盖率是重排臂 recall@3 的理论上限：没进窗口的菜，模型再聪明也选不出来。
//
// 为什么要试多种策略：当前是「按本地得分取前 12 + 每种形态最多 2 道」。
// gold 是人工标的"常见选择"，未必是本地打分最高的——所以可能需要在"分高"和"覆盖广"之间换配方。
import {
  loadDishes, loadScenarios, scoreDishes, buildCandidates, localPicks, formOf,
  MAX_RERANK_CANDIDATES, CATEGORY_NAMES, isDietSafe, isBudgetSafe
} from './eval/lib/kitchen.mjs';
import fs from 'node:fs';
import path from 'node:path';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const dishes = loadDishes();
const scenarios = loadScenarios();
const goldFile = JSON.parse(fs.readFileSync(path.join(HERE, 'eval/goldset.json'), 'utf8'));
const goldById = new Map(goldFile.goldset.map(g => [g.id, g.picks || []]));

/** 策略 1：现状（分数优先 + 每形态 ≤2，家常豁免） */
function stratCurrent(scored, conditions) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const picked = [];
  const used = new Set();
  const perForm = new Map();
  for (const item of scored) {
    if (picked.length >= limit) break;
    if (used.has(item.dish.name)) continue;
    const form = formOf(item.dish.name);
    const cur = perForm.get(form) || 0;
    if (form !== '家常' && cur >= 2) continue;
    perForm.set(form, cur + 1);
    used.add(item.dish.name);
    picked.push(item);
  }
  return picked;
}

/** 策略 2：纯分数（无形态配额） */
function stratPureScore(scored) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  return scored.slice(0, limit);
}

/** 策略 3：纯分数 + 每个分类至少 2 道（分类均衡后再按分数补） */
function stratCategoryBalanced(scored) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const picked = [];
  const used = new Set();
  const perCat = new Map();
  // 第一轮：每个分类先塞 2 道
  for (const item of scored) {
    if (picked.length >= limit) break;
    const cat = item.dish.category;
    const cur = perCat.get(cat) || 0;
    if (cur >= 2) continue;
    perCat.set(cat, cur + 1);
    used.add(item.dish.name);
    picked.push(item);
  }
  // 第二轮：按分数补满
  for (const item of scored) {
    if (picked.length >= limit) break;
    if (used.has(item.dish.name)) continue;
    used.add(item.dish.name);
    picked.push(item);
  }
  return picked;
}

/** 策略 4：分档配额 —— 前 6 按分数，其余 6 道按"形态/分类/价位"新颖度挑 */
function stratExplore(scored) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const head = Math.max(1, Math.floor(limit / 2));
  const picked = [];
  const used = new Set();
  for (const item of scored) {
    if (picked.length >= head) break;
    used.add(item.dish.name);
    picked.push(item);
  }
  // 尾部：优先补"当前候选里没有的形态/分类"，其次补"价位段没覆盖的"
  const forms = new Set(picked.map(p => formOf(p.dish.name)));
  const cats = new Set(picked.map(p => p.dish.category));
  const bands = new Set(picked.map(p => Math.floor((p.dish.cookCost || 0) / 10)));
  const rest = scored.filter(s => !used.has(s.dish.name));
  while (picked.length < limit) {
    let best = null;
    let bestKey = -1;
    for (const item of rest) {
      if (used.has(item.dish.name)) continue;
      const f = formOf(item.dish.name);
      const c = item.dish.category;
      const b = Math.floor((item.dish.cookCost || 0) / 10);
      const novelty = (forms.has(f) ? 0 : 2) + (cats.has(c) ? 0 : 1) + (bands.has(b) ? 0 : 1);
      const key = novelty * 1000 + item.score;
      if (key > bestKey) { bestKey = key; best = item; }
    }
    if (!best) break;
    const f = formOf(best.dish.name);
    forms.add(f);
    cats.add(best.dish.category);
    bands.add(Math.floor((best.dish.cookCost || 0) / 10));
    used.add(best.dish.name);
    picked.push(best);
  }
  return picked;
}

/** 策略 5：分类均衡 + 形态配额（两者叠加） */
function stratBoth(scored) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const picked = [];
  const used = new Set();
  const perForm = new Map();
  const perCat = new Map();
  // 先按分类均衡 + 形态配额一起筛
  for (const item of scored) {
    if (picked.length >= limit) break;
    const cat = item.dish.category;
    const form = formOf(item.dish.name);
    if ((perCat.get(cat) || 0) >= 4) continue;
    if (form !== '家常' && (perForm.get(form) || 0) >= 2) continue;
    perCat.set(cat, (perCat.get(cat) || 0) + 1);
    perForm.set(form, (perForm.get(form) || 0) + 1);
    used.add(item.dish.name);
    picked.push(item);
  }
  for (const item of scored) {
    if (picked.length >= limit) break;
    if (used.has(item.dish.name)) continue;
    used.add(item.dish.name);
    picked.push(item);
  }
  return picked;
}

const STRATS = {
  '现状（分数+形态≤2）': stratCurrent,
  '纯分数': stratPureScore,
  '分类均衡（每类≥2）': stratCategoryBalanced,
  '探索型（6分高+6新颖）': stratExplore,
  '分类均衡+形态≤2': stratBoth
};

const report = {};
for (const [name, fn] of Object.entries(STRATS)) {
  let covSum = 0, covN = 0, candSum = 0;
  const perScenario = [];
  for (const sc of scenarios) {
    const gold = goldById.get(sc.id) || [];
    if (gold.length === 0) continue;
    const scored = scoreDishes(dishes, sc.conditions, sc.priority || 'balanced');
    const cands = fn(scored, sc.conditions).map(c => c.dish.name);
    const inWin = gold.filter(g => cands.includes(g)).length;
    covSum += inWin / gold.length;
    covN++;
    candSum += cands.length;
    perScenario.push({ id: sc.id, cov: inWin / gold.length, n: cands.length });
  }
  const cov = covSum / covN;
  report[name] = { coverage: cov, avgCand: candSum / covN, perScenario };
  console.log('  ' + name.padEnd(24) + ' 覆盖率 ' + cov.toFixed(3) +
    '   平均候选数 ' + (candSum / covN).toFixed(1));
}

// 顺便看看：gold 在本地得分里排第几（解释为什么覆盖率低）
const ranks = [];
for (const sc of scenarios) {
  const gold = goldById.get(sc.id) || [];
  if (gold.length === 0) continue;
  const scored = scoreDishes(dishes, sc.conditions, sc.priority || 'balanced');
  const pos = new Map(scored.map((s, i) => [s.dish.name, i + 1]));
  for (const g of gold) {
    const r = pos.get(g);
    if (r) ranks.push(r);
  }
}
ranks.sort((a, b) => a - b);
const pct = (p) => ranks[Math.min(ranks.length - 1, Math.floor(ranks.length * p))];
console.log('');
console.log('  gold 在本地得分里的排名分布（' + ranks.length + ' 道）：');
console.log('    中位 ' + pct(0.5) + ' ｜ P75 ' + pct(0.75) + ' ｜ P90 ' + pct(0.9) +
  ' ｜ 进前 12 的比例 ' + (ranks.filter(r => r <= 12).length / ranks.length).toFixed(3) +
  ' ｜ 进前 20 ' + (ranks.filter(r => r <= 20).length / ranks.length).toFixed(3));

fs.writeFileSync(path.join(HERE, 'candidate-strategies.json'),
  JSON.stringify(report, null, 2), 'utf8');
console.log('');
console.log('已写出 tools/candidate-strategies.json');
