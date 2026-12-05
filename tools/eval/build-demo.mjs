/**
 * build-demo.mjs — 生成零安装的 Web 复现台（demo/index.html）
 *
 * 为什么要构建成一个自包含的单文件
 * ------------------------------
 * 评委拿到的是"一个链接"或"一个可以直接双击打开的文件"。如果拆成 html + js + json，
 * 双击走 file:// 时 ES module 与 fetch 都会被浏览器的同源策略挡掉，等于白做。
 * 所以这里把三样东西内联进同一个 HTML：
 *   ① 引擎：tools/eval/lib/engine.mjs 原文（去掉 export 关键字），与 App 逐行对应
 *   ② 数据：499 道菜（从 LocalDishes_*.ets 解析）+ 40 个评测场景
 *   ③ 存档：某次真实评测运行里模型的 top-3（只保留菜名；原始 JSON 未存档）
 *
 * 单文件也意味着它可以直接部署到任意静态托管（Vercel / Cloudflare Pages / Gitee Pages），
 * 不需要构建、不需要后端。
 *
 * 用法
 * ----
 *   node tools/eval/build-demo.mjs
 *   → 输出 demo/index.html（并打印体积与摘要）
 */
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadDishes, loadScenarios, DEFAULT_MODEL } from './lib/kitchen.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..', '..');
const DEMO_DIR = join(ROOT, 'demo');
const TEMPLATE = join(DEMO_DIR, '_template.html');
const ENGINE = join(HERE, 'lib', 'engine.mjs');
const OUT = join(DEMO_DIR, 'index.html');

// 存档：优先用"修复后 + 原始顺序"那次运行（最接近当前代码行为）
const SAMPLE_CANDIDATES = [
  join(HERE, 'results', '20261205065919-fix-file.csv'),
  join(HERE, 'results', '2026-12-05-run2-result.csv')
];

const PRESET_IDS = ['S01', 'S05', 'S12', 'S19', 'S28', 'S39'];

/** 从评测归档 CSV 里取出每个场景 rerank 臂的 top-3 */
function loadSampleRun() {
  const file = SAMPLE_CANDIDATES.find(p => existsSync(p));
  if (!file) {
    return { note: '无存档运行（请先跑一次 node tools/eval/run.mjs）', byId: {} };
  }
  const text = readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
  const lines = text.trim().split('\n');
  const head = lines[0].split(',');
  const idx = {};
  head.forEach((h, i) => { idx[h] = i; });
  const byId = {};
  for (const line of lines.slice(1)) {
    const cells = line.split(',');
    if (cells[idx.arm] !== 'rerank') continue;
    const id = cells[idx.scenario];
    if (byId[id]) continue; // 只取第一轮
    const names = [cells[idx.top1], cells[idx.top2], cells[idx.top3]].filter(Boolean);
    byId[id] = { names };
  }
  const name = file.split(/[\\/]/).pop();
  return {
    note: '来自 2026-12-05 的真实评测运行（qwen-flash, temperature=0.3, 归档文件 ' + name + '）',
    byId
  };
}

function stripExports(src) {
  return src.replace(/^export (const|function|async function|let) /gm, '$1 ');
}

function main() {
  const template = readFileSync(TEMPLATE, 'utf8');
  const engine = stripExports(readFileSync(ENGINE, 'utf8'));
  const dishes = loadDishes();
  const scenarios = loadScenarios();
  const sample = loadSampleRun();

  // 只保留决策链路真正需要的字段，避免把 200KB 的无用字段塞进页面
  const slim = dishes.map(d => ({
    name: d.name,
    icon: d.icon,
    category: d.category,
    cookTime: d.cookTime,
    cookCost: d.cookCost,
    deliveryTime: d.deliveryTime,
    deliveryCost: d.deliveryCost,
    requiredIngredients: d.requiredIngredients,
    isSpicy: d.isSpicy,
    hasCoriander: d.hasCoriander,
    isSeafood: d.isSeafood,
    isVegetarian: d.isVegetarian,
    timeRank: d.timeRank,
    budgetRank: d.budgetRank,
    reason: d.reason
  }));

  const dataBlock = [
    '// ==================== 内联数据（构建时生成，勿手改） ====================',
    'const DISHES = ' + JSON.stringify(slim) + ';',
    'const SCENARIOS = ' + JSON.stringify(scenarios.map(s => ({
      id: s.id, title: s.title, conditions: s.conditions, userNote: s.userNote || '', priority: s.priority
    }))) + ';',
    'const SAMPLE_RUN = ' + JSON.stringify(sample) + ';',
    'const PRESET_IDS = ' + JSON.stringify(PRESET_IDS) + ';',
    'const MODEL = ' + JSON.stringify(DEFAULT_MODEL) + ';'
  ].join('\n');

  let html = template
    .replace('/*__ENGINE__*/', () => engine)
    .replace('/*__DATA__*/', () => dataBlock)
    .replace(/__DISH_COUNT__/g, String(dishes.length))
    .replace(/__BUILT_AT__/g, new Date().toISOString().slice(0, 16).replace('T', ' '))
    .replace(/__MODEL__/g, DEFAULT_MODEL);

  if (html.includes('__ENGINE__') || html.includes('__DATA__')) {
    console.error('占位符替换失败：模板里仍有未替换的标记');
    process.exit(1);
  }

  writeFileSync(OUT, html, 'utf8');
  const kb = Math.round(Buffer.byteLength(html, 'utf8') / 1024);
  console.log('已生成 demo/index.html（' + kb + ' KB）');
  console.log('  菜品 ' + dishes.length + ' 道 ｜ 场景 ' + scenarios.length + ' 个 ｜ 存档返回 ' + Object.keys(sample.byId).length + ' 个场景');
  console.log('  预设场景：' + PRESET_IDS.join(' / '));
}

main();
