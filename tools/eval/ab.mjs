// tools/eval/ab.mjs
//
// 【这是什么】
// 提示词 A/B 对照：同一批 60 场景、同一批候选、同一模型、同一 temperature，
// 只换提示词版本（v1 线上 / v2 见 prompts/v2.mjs），逐场景配对比较。
//
// 【为什么要配对】
// 场景之间难度差异极大，直接比均值会被"难题"主导。配对后只看**同一个场景内**
// v1→v2 的方向，用符号检验判断"改善是不是靠运气"。
//
// 【用法】
//   需要 DASHSCOPE_API_KEY
//   node tools/eval/ab.mjs [--model qwen-plus] [--only v1,v2] [--limit 60]
//
// 【诚实约定】
// 如果 v2 在关键指标上没有显著优于 v1，脚本会直接打印"无显著差异"，
// 不允许把 p=0.6 说成"有提升趋势"。

import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';
import {
  loadDishes, loadScenarios, scoreDishes, buildCandidates, isDietSafe, isBudgetSafe,
  formOf, buildSystemPrompt, buildRerankPrompt, buildConditionsBlock, extractJsonObject,
  validateRerank, callChat, RESULT_COUNT, MAX_REASON_LEN
} from './lib/kitchen.mjs';
import { buildSystemPromptV2, buildRerankPromptV2 } from './prompts/v2.mjs';
import { buildSystemPromptV3, buildRerankPromptV3 } from './prompts/v3.mjs';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

function readKey() {
  if (process.env.DASHSCOPE_API_KEY) return process.env.DASHSCOPE_API_KEY.trim();
  try {
    return (execSync(
      'powershell -NoProfile -Command "[Environment]::GetEnvironmentVariable(\'DASHSCOPE_API_KEY\',\'User\')"',
      { encoding: 'utf8' }) || '').trim();
  } catch (_) {
    return '';
  }
}

const KEY = readKey();
if (!KEY) {
  console.error('缺少 DASHSCOPE_API_KEY');
  process.exit(1);
}
const MODEL = arg('model', 'qwen-plus');
const LIMIT = Number(arg('limit', '60'));

const dishes = loadDishes();
const byName = new Map(dishes.map(d => [d.name, d]));
const scenarios = [...loadScenarios()].slice(0, LIMIT);

// ---------- 度量（与 run.mjs 同口径，保证可对比） ----------
function citesConcreteEvidence(reason, conditions, userNote, dishName) {
  const r = String(reason || '');
  if (r === '') return 0;
  for (const ing of conditions.ingredients) {
    if (ing && r.indexOf(ing) >= 0) return 1;
  }
  const dish = dishName ? byName.get(dishName) : null;
  if (dish && Array.isArray(dish.requiredIngredients)) {
    for (const ing of dish.requiredIngredients) {
      if (ing && ing.length >= 2 && r.indexOf(ing) >= 0) return 1;
    }
  }
  for (const d of conditions.dietLabels) {
    if (d && r.indexOf(d) >= 0) return 1;
  }
  if (/[0-9]+\s*(分钟|元|块)/.test(r)) return 1;
  if (/(两个人|俩人|两人|一个人|一人|三口|全家)/.test(r)) return 1;
  if (userNote) {
    const clean = String(userNote).replace(/[\s，。、！？,.!?]/g, '');
    for (let i = 0; i + 2 <= clean.length; i++) {
      if (r.indexOf(clean.slice(i, i + 2)) >= 0) return 1;
    }
  }
  return 0;
}

/** 双侧符号检验（离散精确法） */
function signTest(wins, losses) {
  const n = wins + losses;
  if (n === 0) return 1;
  let tail = 0;
  const k = Math.min(wins, losses);
  for (let i = 0; i <= k; i++) {
    let c = 1;
    for (let j = 0; j < i; j++) c = c * (n - j) / (j + 1);
    tail += c / Math.pow(2, n);
  }
  return Math.min(1, 2 * tail);
}

const goldFile = JSON.parse(fs.readFileSync(path.join(HERE, 'goldset.json'), 'utf8'));
const goldById = new Map(goldFile.goldset.map(g => [g.id, g.picks || []]));

// ---------- 提示词版本 ----------
const VERSIONS = {
  v1: {
    system: () => buildSystemPrompt(),
    user: (c, cands, note) => buildRerankPrompt(c, cands, note)
  },
  v2: {
    system: () => buildSystemPromptV2(),
    user: (c, cands, note) => buildRerankPromptV2(c, cands, note, buildConditionsBlock, RESULT_COUNT)
  },
  v3: {
    system: () => buildSystemPromptV3(),
    user: (c, cands, note) => buildRerankPromptV3(c, cands, note, buildConditionsBlock, RESULT_COUNT)
  }
};

const versionsToRun = arg('only', 'v1,v2').split(',').map(s => s.trim()).filter(v => VERSIONS[v]);
if (versionsToRun.length === 0) {
  console.error('没有可用版本：' + arg('only', ''));
  process.exit(1);
}

const rows = [];
const startedAt = Date.now();

for (let si = 0; si < scenarios.length; si++) {
  const sc = scenarios[si];
  const conditions = sc.conditions;
  const note = sc.userNote || '';
  const scored = scoreDishes(dishes, conditions, sc.priority || 'balanced');
  const candidates = buildCandidates(scored, conditions);
  const candidateNames = candidates.map(c => c.name);
  const gold = goldById.get(sc.id) || [];

  for (const v of versionsToRun) {
    const systemPrompt = VERSIONS[v].system();
    const userPrompt = VERSIONS[v].user(conditions, candidates, note);
    let items = [];
    let failReason = '';
    let tokens = 0;
    let latencyMs = 0;
    try {
      const res = await callChat({
        apiKey: KEY, model: MODEL, systemPrompt, userPrompt, temperature: 0.3
      });
      tokens = res.tokens || 0;
      latencyMs = res.latencyMs || 0;
      const jsonText = extractJsonObject(res.content || '');
      if (jsonText === '') {
        failReason = '非 JSON';
      } else {
        const r = validateRerank(JSON.parse(jsonText), candidateNames, conditions);
        items = r.items;
        if (items.length === 0) failReason = '闸门全拒';
      }
    } catch (e) {
      failReason = e.message || String(e);
    }

    const names = items.map(i => i.name);
    const goldSet = new Set(gold);
    const hits = names.filter(n => goldSet.has(n)).length;
    let violations = 0;
    let hallucinated = 0;
    for (const n of names) {
      const d = byName.get(n);
      if (!d) { hallucinated++; continue; }
      if (!isDietSafe(d, conditions.diet) || !isBudgetSafe(d, conditions.budget)) violations++;
    }
    const cited = items.filter(it => citesConcreteEvidence(it.reason, conditions, note, it.name)).length;
    const reasonLong = items.filter(it => String(it.reason || '').length > MAX_REASON_LEN).length;

    rows.push({
      id: sc.id, version: v,
      hits, goldTotal: gold.length,
      recall: gold.length === 0 ? null : hits / gold.length,
      uniqForms: new Set(names.map(formOf)).size,
      reasonCites: items.length === 0 ? 0 : cited / items.length,
      violations, hallucinated, returned: names.length,
      reasonTooLong: reasonLong,
      tokens, latencyMs, failReason,
      names
    });
  }
  process.stdout.write('\r  ' + (si + 1) + ' / ' + scenarios.length + ' 个场景 × ' +
    versionsToRun.length + ' 版 … ' + Math.round((Date.now() - startedAt) / 1000) + 's');
  fs.writeFileSync(path.join(HERE, '.ab-progress.json'),
    JSON.stringify({ done: si + 1, total: scenarios.length }), 'utf8');
}
process.stdout.write('\n');

// ---------- 汇总 ----------
function mean(arr) {
  const xs = arr.filter(x => x !== null && x !== undefined);
  return xs.length === 0 ? 0 : xs.reduce((a, b) => a + b, 0) / xs.length;
}

const summary = versionsToRun.map(v => {
  const rs = rows.filter(r => r.version === v);
  const withGold = rs.filter(r => r.recall !== null);
  return {
    version: v,
    parseRate: rs.filter(r => r.failReason === '').length / rs.length,
    recall: mean(withGold.map(r => r.recall)),
    uniqForms: mean(rs.map(r => r.uniqForms)),
    reasonCites: mean(rs.map(r => r.reasonCites)),
    violations: rs.reduce((a, r) => a + r.violations, 0) / rs.length,
    hallucination: rs.reduce((a, r) => a + r.hallucinated, 0) / rs.length,
    tokens: mean(rs.map(r => r.tokens)),
    latency: mean(rs.map(r => r.latencyMs)),
    reasonTooLong: rs.reduce((a, r) => a + r.reasonTooLong, 0)
  };
});

// ---------- 配对检验 ----------
function paired(metric) {
  if (versionsToRun.length !== 2) return null;
  const [a, b] = versionsToRun;
  const byId = new Map();
  for (const r of rows) {
    if (!byId.has(r.id)) byId.set(r.id, {});
    byId.get(r.id)[r.version] = r;
  }
  let wins = 0, losses = 0, ties = 0;
  for (const [, pair] of byId) {
    const x = pair[a] ? pair[a][metric] : null;
    const y = pair[b] ? pair[b][metric] : null;
    if (x === null || y === null || x === undefined || y === undefined) continue;
    if (y > x) wins++;
    else if (y < x) losses++;
    else ties++;
  }
  return { wins, losses, ties, p: signTest(wins, losses) };
}

const tag = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19).replace('T', '-');
const outDir = path.join(HERE, 'out', 'ab-' + tag);
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, 'rows.json'), JSON.stringify(rows, null, 2), 'utf8');
fs.writeFileSync(path.join(outDir, 'summary.json'),
  JSON.stringify({ model: MODEL, temperatures: 0.3, scenarios: scenarios.length, summary }, null, 2), 'utf8');

const fmt = x => (typeof x === 'number' ? (Math.round(x * 1000) / 1000).toString() : String(x));
const lines = [];
lines.push('# 提示词 A/B 对照（' + versionsToRun.join(' vs ') + '）');
lines.push('');
lines.push('场景 ' + scenarios.length + ' 个 ｜ 模型 ' + MODEL + ' ｜ temperature 0.3 ｜ 菜品库 ' + dishes.length + ' 道');
lines.push('');
lines.push('| 版本 | 解析率 | recall@3 | 平均形态数 | 理由引用具体证据 | 违反率 | 幻觉率 | 平均 tokens | P50 延迟 |');
lines.push('|---|---|---|---|---|---|---|---|---|');
for (const s of summary) {
  lines.push('| ' + s.version + ' | ' + Math.round(s.parseRate * 100) + '% | ' + fmt(s.recall) +
    ' | ' + fmt(s.uniqForms) + ' | ' + fmt(s.reasonCites) + ' | ' +
    fmt(s.violations) + ' | ' + fmt(s.hallucination) + ' | ' + Math.round(s.tokens) +
    ' | ' + Math.round(s.latency) + 'ms |');
}
lines.push('');

const checks = [
  ['recall', 'recall@3'],
  ['uniqForms', '平均形态数'],
  ['reasonCites', '理由引用具体证据']
];
lines.push('## 配对符号检验（逐场景比较，' + versionsToRun[0] + ' → ' + versionsToRun[1] + '）');
lines.push('');
lines.push('| 指标 | 上升 | 下降 | 持平 | p 值 | 结论 |');
lines.push('|---|---|---|---|---|---|');
for (const [key, label] of checks) {
  const p = paired(key);
  if (p === null) continue;
  const verdict = p.p < 0.05
    ? (p.wins > p.losses ? '**显著提升**' : '**显著下降**')
    : '无显著差异';
  lines.push('| ' + label + ' | ' + p.wins + ' | ' + p.losses + ' | ' + p.ties +
    ' | ' + (Math.round(p.p * 10000) / 10000) + ' | ' + verdict + ' |');
}
lines.push('');
lines.push('> 判读规则：p ≥ 0.05 一律写「无显著差异」，不写"有上升趋势"这种模糊结论。');
lines.push('');
const md = lines.join('\n');
fs.writeFileSync(path.join(outDir, 'summary.md'), md, 'utf8');

const archive = path.join(HERE, 'results', tag + '-ab-' + versionsToRun.join('-') + '.md');
fs.writeFileSync(archive, md, 'utf8');

console.log('');
console.log(md);
console.log('已归档：' + path.relative(process.cwd(), archive));
console.log('明细：' + path.relative(process.cwd(), path.join(outDir, 'rows.json')));
