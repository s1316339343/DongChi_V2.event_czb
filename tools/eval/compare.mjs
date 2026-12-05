/**
 * compare.mjs — 两次评测运行之间的配对比较（含符号检验）
 *
 * 为什么需要它
 * ------------
 * "A 的 recall 是 0.133、B 是 0.072"这种话不能直接下结论：40 个场景 × 3 道 gold = 120 个
 * 命中格，差 5 个格子完全可能是噪声。所以要看**逐场景配对**的结果：A 赢几局、B 赢几局、
 * 平几局，再做符号检验（binomial test, p=0.5）。平局不参与检验。
 *
 * 用法
 * ----
 *   node tools/eval/compare.mjs <A.csv> <B.csv>
 *   node tools/eval/compare.mjs <A.csv> <B.csv> --arm rerank      # 文件里含多个方案时指定
 *   node tools/eval/compare.mjs <A.csv> <B.csv> --metric recall   # 默认按命中道数(hits)
 */
import { readFileSync } from 'node:fs';

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const positional = process.argv.slice(2).filter(a => !a.startsWith('--'));
const [fileA, fileB] = positional;
if (!fileA || !fileB) {
  console.error('用法：node tools/eval/compare.mjs <A.csv> <B.csv> [--arm rerank] [--metric recall]');
  process.exit(1);
}

const METRIC = arg('metric', 'hits');

function loadCsv(path) {
  const text = readFileSync(path, 'utf8').replace(/^\uFEFF/, '');
  const lines = text.trim().split('\n');
  const head = lines[0].split(',');
  const rows = lines.slice(1).map(line => {
    const cells = line.split(',');
    const o = {};
    head.forEach((h, i) => { o[h] = cells[i]; });
    return o;
  });
  return { head, rows };
}

const A = loadCsv(fileA);
const B = loadCsv(fileB);
const armsA = [...new Set(A.rows.map(r => r.arm))];
const armsB = [...new Set(B.rows.map(r => r.arm))];
const armA = arg('armA', arg('arm', armsA.find(a => armsB.includes(a)) || null));
const armB = arg('armB', arg('arm', armsA.find(a => armsB.includes(a)) || null));
const arm = armA;
if (!arm) {
  console.error('两个文件没有共同方案。A=' + armsA.join('/') + ' B=' + armsB.join('/'));
  process.exit(1);
}

/** 同一文件可能有多轮重复，先按场景取均值，保证配对唯一 */
function perScenario(file, which) {
  const map = new Map();
  for (const r of file.rows) {
    if (r.arm !== which) continue;
    const cur = map.get(r.scenario) || { sum: 0, n: 0 };
    cur.sum += Number(r[METRIC]);
    cur.n++;
    map.set(r.scenario, cur);
  }
  const out = new Map();
  for (const [k, v] of map) out.set(k, v.sum / v.n);
  return out;
}

const a = perScenario(A, armA);
const b = perScenario(B, armB);
const ids = [...a.keys()].filter(k => b.has(k)).sort();

let winA = 0;
let winB = 0;
let tie = 0;
const detail = [];
for (const id of ids) {
  const va = a.get(id);
  const vb = b.get(id);
  if (va > vb + 1e-9) { winA++; detail.push(`${id} A>B (${va} vs ${vb})`); }
  else if (vb > va + 1e-9) { winB++; detail.push(`${id} B>A (${va} vs ${vb})`); }
  else tie++;
}

const n = winA + winB;
let p = 1;
if (n > 0) {
  const k = Math.min(winA, winB);
  let acc = 0;
  for (let i = 0; i <= k; i++) {
    let c = 1;
    for (let j = 0; j < i; j++) c = c * (n - j) / (j + 1);
    acc += c / Math.pow(2, n);
  }
  p = Math.min(1, acc * 2);
}

const meanA = ids.reduce((s, id) => s + a.get(id), 0) / ids.length;
const meanB = ids.reduce((s, id) => s + b.get(id), 0) / ids.length;

console.log('=== 配对比较（A 方案：' + armA + ' ｜ B 方案：' + armB + ' ｜ 指标：' + METRIC + '） ===');
console.log('  A = ' + fileA);
console.log('  B = ' + fileB);
console.log(`  场景 ${ids.length} 个 ｜ 均值 A=${meanA.toFixed(3)} B=${meanB.toFixed(3)}`);
console.log('');
console.log(`  A 更好 ${winA} 局 ｜ B 更好 ${winB} 局 ｜ 平 ${tie} 局`);
console.log(`  符号检验（binomial, p=0.5，仅计不一致的 ${n} 局）：p = ${p.toFixed(4)}`);
console.log(`  判定：${p < 0.05 ? '差异显著（p<0.05）' : '差异不显著（p>=0.05），不能据此宣称优劣'}`);
console.log('');
if (detail.length) {
  console.log('  不一致的场景：');
  for (const d of detail) console.log('    ' + d);
}
