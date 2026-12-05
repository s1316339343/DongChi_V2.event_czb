/**
 * 构建 A2 标注工作纸（build-worksheet）
 *
 * 用途
 * ----
 * gold set 标注的难点不是"判断哪道菜合理"，而是"记忆里凑不出 498 道库里到底有哪几道
 * 既符合预算又符合忌口"。手工翻 4 个数据文件会把 40 分钟变成一整天。
 *
 * 本脚本做两件事：
 *   1. 直接解析 entry/src/main/ets/service/LocalDishes_*.ets（唯一数据源，不复制数据），
 *      按与 RecommendService.retrieveCandidates 完全一致的硬约束规则，算出每个场景的合法池；
 *   2. 生成 worksheet.md（人工标注用）与 goldset.template.json（可直接填的骨架）。
 *
 * 刻意不做的事
 * ------------
 * · **不按算法打分排序**：工作纸按「分类 → 菜名」排序。如果按本地打分从高到低排，
 *   标注者会被算法意见锚定，gold set 就失去独立性（等于让算法给自己出考题）。
 * · **不替人做选择**：池子里每道菜都合法，选哪 3–5 道是人的判断，脚本只负责把
 *   合法集合摆出来。
 *
 * 用法
 * ----
 *   node tools/eval/build-worksheet.mjs            # 生成工作纸与模板
 *   node tools/eval/build-worksheet.mjs --check    # 校验已填写的 goldset.json
 */
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..', '..');
const ETS_DIR = join(ROOT, 'entry', 'src', 'main', 'ets', 'service');
const SHARDS = ['LocalDishes_0.ets', 'LocalDishes_1.ets', 'LocalDishes_2.ets', 'LocalDishes_3.ets'];

const CATEGORY_NAMES = ['家常清淡', '重口过瘾', '健康轻食', '快餐速食'];
const TIME_LABELS = ['10分钟搞定', '30分钟', '1小时以上'];
const BUDGET_LABELS = ['10元以内', '20元以内', '50元以内', '不设限'];
const DIET_LABELS = ['不吃辣', '不吃香菜', '不吃海鲜', '素食'];

// ---------- 解析 .ets 里的对象字面量数组 ----------

function splitTopLevel(src, sep) {
  const parts = [];
  let cur = '';
  let inStr = false;
  let q = '';
  let depth = 0;
  for (const ch of src) {
    if (inStr) {
      cur += ch;
      if (ch === q) inStr = false;
      continue;
    }
    if (ch === "'" || ch === '"') {
      inStr = true;
      q = ch;
      cur += ch;
      continue;
    }
    if (ch === '[' || ch === '{') depth++;
    if (ch === ']' || ch === '}') depth--;
    if (ch === sep && depth === 0) {
      parts.push(cur);
      cur = '';
      continue;
    }
    cur += ch;
  }
  if (cur.trim() !== '') parts.push(cur);
  return parts;
}

function parseValue(raw) {
  const v = raw.trim();
  if (v.startsWith('[')) {
    const inner = v.slice(1, v.lastIndexOf(']'));
    return splitTopLevel(inner, ',').map(x => parseValue(x));
  }
  if (v.startsWith("'") || v.startsWith('"')) {
    return v.slice(1, -1);
  }
  if (v === 'true') return true;
  if (v === 'false') return false;
  const n = Number(v);
  return Number.isNaN(n) ? v : n;
}

function parseObjects(fileName) {
  const src = readFileSync(join(ETS_DIR, fileName), 'utf8');
  const body = src.slice(src.indexOf('['));
  const objects = [];
  let depth = 0;
  let cur = '';
  let inStr = false;
  let q = '';
  for (const ch of body) {
    if (inStr) {
      if (depth >= 1) cur += ch;
      if (ch === q) inStr = false;
      continue;
    }
    if (ch === "'" || ch === '"') {
      inStr = true;
      q = ch;
      if (depth >= 1) cur += ch;
      continue;
    }
    if (ch === '{') {
      depth++;
      if (depth === 1) cur = '';
      else cur += ch;
      continue;
    }
    if (ch === '}') {
      depth--;
      if (depth === 0) {
        objects.push(cur);
        cur = '';
      } else {
        cur += ch;
      }
      continue;
    }
    if (depth >= 1) cur += ch;
  }
  return objects.map(block => {
    const dish = {};
    for (const entry of splitTopLevel(block, ',')) {
      const idx = entry.indexOf(':');
      if (idx < 0) continue;
      dish[entry.slice(0, idx).trim()] = parseValue(entry.slice(idx + 1));
    }
    return dish;
  });
}

function loadDishes() {
  const all = [];
  for (const shard of SHARDS) all.push(...parseObjects(shard));
  return all;
}

// ---------- 与 RecommendService.retrieveCandidates 一致的硬约束 ----------

function isDietSafe(dish, diet) {
  if (diet.includes(0) && dish.isSpicy) return false;
  if (diet.includes(1) && dish.hasCoriander) return false;
  if (diet.includes(2) && dish.isSeafood) return false;
  if (diet.includes(3) && !dish.isVegetarian) return false;
  return true;
}

function isBudgetSafe(dish, budget) {
  return budget < 0 || dish.budgetRank <= budget;
}

function legalPool(dishes, conditions) {
  return dishes
    .filter(d => isDietSafe(d, conditions.diet) && isBudgetSafe(d, conditions.budget))
    .sort((a, b) => (a.category - b.category) || a.name.localeCompare(b.name, 'zh'));
}

/**
 * 参考池 = 合法池 ∩ 用户选择的分类 ∩ 不比要求更慢。
 *
 * 为什么需要它：合法池平均 343 道（只有忌口与预算是硬过滤，分类与时间只影响打分），
 * 让人从 343 行里挑 3 道是不现实的。这里再做两层"人本来就会做的"收窄：
 *   · 分类 = 用户选的口味方向（家常清淡的人不会去翻快餐）
 *   · timeRank <= time（比要求更慢的菜，在这个处境下就是不合理的）
 * 收窄只发生在**呈现**上：--check 校验的仍是完整合法池，所以你在参考池外
 * 写一道你自己认为合理的菜，也不会被判不合格。
 */
function referencePool(dishes, conditions) {
  return legalPool(dishes, conditions).filter(d => {
    if (d.category !== conditions.category) return false;
    if (conditions.time >= 0 && d.timeRank > conditions.time) return false;
    return true;
  });
}

// ---------- 输出 ----------

function buildWorksheet(dishes, scenarios) {
  const lines = [];
  lines.push('# A2 标注工作纸（自动生成，勿手改）');
  lines.push('');
  lines.push(`> 数据源：\`entry/src/main/ets/service/LocalDishes_*.ets\`，共 **${dishes.length}** 道。`);
  lines.push('> 硬约束（忌口 / 预算）已由脚本套用，**池子里每一道都合法**，你只需判断"合不合理"。');
  lines.push('> 排序为「分类 → 菜名」，**不是**算法打分顺序——请勿据此猜系统会推谁。');
  lines.push('');
  lines.push('## 标注规则（先读，再动手）');
  lines.push('');
  lines.push('对每个场景，从这个池子里挑 **3–5 道**「一个懂吃的人在这个处境下真会选」的菜：');
  lines.push('');
  lines.push('| 规则 | 说明 |');
  lines.push('|---|---|');
  lines.push('| R1 硬约束 | 池子已保证，无需再判。若你认为池子里某道明显不合理（如数据标错），在 `note` 里记下菜名 |');
  lines.push('| R2 场景贴合 | 口味方向、时间档、预算档越贴合，越应该进 gold |');
  lines.push('| R3 处境合理 | 软条件要当真："不想动手"就别选要洗锅的；"两人吃"就避开单人份小食 |');
  lines.push('| R4 可执行性 | 食材越少、步骤越简单，越符合"能马上吃到"的场景预期 |');
  lines.push('| 排除 | 名字都对但场合不对的（重口分类里的白粥），宁缺勿滥 |');
  lines.push('| 数量 | 3 道为下限，5 道为上限；池子不足 3 道时有几道写几道，并在 `note` 说明 |');
  lines.push('| 库外理想菜 | 你很想选、但库里没有的菜，写进 `missing` 而不是 `picks`。它不是错误，会汇总成"需求缺口"证据 |');
  lines.push('');
  lines.push('> 独立性要求：**凭直觉先写，再对照本表核验**。如果你先读完整个池子再写，gold');
  lines.push('> 会不自觉地向"列表里眼熟的那些"收敛，评测就变成自证。');
  lines.push('');
  lines.push('---');
  lines.push('');

  for (const sc of scenarios) {
    const c = sc.conditions;
    const legal = legalPool(dishes, c);
    const pool = referencePool(dishes, c);
    lines.push(`## ${sc.id} · ${sc.title}`);
    lines.push('');
    lines.push(`- 合法池（忌口 + 预算）：**${legal.length} 道**　｜　参考池（再收窄到本分类与本时间档）：**${pool.length} 道**`);
    lines.push(`- 在测什么：${sc.why}`);
    lines.push(`- 条件：${c.categoryName} / ${c.timeLabel} / ${c.budgetLabel} / 忌口：${c.dietLabels.length ? c.dietLabels.join('、') : '无'} / 食材：${c.ingredients.length ? c.ingredients.join('、') : (c.hasNoIngredients ? '无' : '未填')}${sc.userNote ? ' / 补充：' + sc.userNote : ''}`);
    lines.push('');
    if (pool.length === 0) {
      lines.push('**参考池为空** —— 本分类 + 本时间档 + 本预算下没有任何一道菜。请判断：');
      lines.push('① 它是否正该作为「冲突检测必须触发」的用例；② 是否需要给菜品库补数据。');
      lines.push('（若你认为别的分类里某道菜也合理，可以直接写进 picks，--check 只校验忌口与预算。）');
      lines.push('');
      continue;
    }
    lines.push('| # | 菜名 | 自己做 | 成本 | 所需食材 | 素食 |');
    lines.push('|---|---|---|---|---|---|');
    pool.forEach((d, i) => {
      lines.push(`| ${i + 1} | ${d.name} | ${d.cookTime} | ${d.cookCost}元 | ${(d.requiredIngredients || []).join('、')} | ${d.isVegetarian ? '是' : ''} |`);
    });
    lines.push('');
  }
  return lines.join('\n');
}

function buildTemplate(dishes, scenarios) {
  return {
    version: '1.0.0',
    _readme: 'A2 gold set：每个场景 3–5 道"合理菜"，菜名必须与 LocalDishes 完全一致。你在库里找不到、但确实想吃的菜写进 missing（不算错，会汇总成"需求缺口"），note 记录判断依据与例外。',
    _rules: [
      'R1 硬约束由 build-worksheet 的池子保证',
      'R2 场景贴合（口味/时间/预算档位）',
      'R3 处境合理（软条件要当真）',
      'R4 越简单越可执行越好',
      '排除名字对但场合不对的菜；3–5 道，宁缺勿滥',
      '池子不足 3 道时，有几道写几道，--check 不会因此报错',
      'idealButMissing：库里没有但你真会选的菜写进 missing，不得写进 picks（picks 必须库内命中）'
    ],
    annotator: '',
    annotatedAt: '',
    goldset: scenarios.map(sc => ({
      id: sc.id,
      title: sc.title,
      poolSize: referencePool(dishes, sc.conditions).length,
      picks: [],
      missing: [],
      note: ''
    }))
  };
}

// ---------- --check：校验填写结果 ----------

function checkGoldset(dishes, scenarios) {
  const file = join(HERE, 'goldset.json');
  if (!existsSync(file)) {
    console.error('未找到 tools/eval/goldset.json，请先复制 goldset.template.json 再填写。');
    process.exitCode = 1;
    return;
  }
  const data = JSON.parse(readFileSync(file, 'utf8'));
  const byId = new Map(scenarios.map(s => [s.id, s]));
  const byName = new Map(dishes.map(d => [d.name, d]));
  const problems = [];
  const gaps = [];
  const filled = data.goldset.filter(g => Array.isArray(g.picks) && g.picks.length > 0);
  for (const g of data.goldset) {
    const sc = byId.get(g.id);
    if (!sc) {
      problems.push(`${g.id}: 场景不存在`);
      continue;
    }
    // missing 是"用户想要但库里没有"的菜：不是错误，而是需求缺口证据
    if (Array.isArray(g.missing)) {
      for (const name of g.missing) {
        if (byName.has(name)) {
          problems.push(`${g.id}: 「${name}」其实在库里，应写进 picks 而不是 missing`);
        } else {
          gaps.push({ id: g.id, name });
        }
      }
    }
    if (!Array.isArray(g.picks) || g.picks.length === 0) {
      problems.push(`${g.id}: 未标注`);
      continue;
    }
    if (g.picks.length > 5) problems.push(`${g.id}: 标了 ${g.picks.length} 道（上限 5）`);
    const poolSize = legalPool(dishes, sc.conditions).length;
    const minRequired = Math.min(3, poolSize);
    if (g.picks.length < minRequired) problems.push(`${g.id}: 只标了 ${g.picks.length} 道（合法池 ${poolSize} 道，下限 ${minRequired}）`);
    const seen = new Set();
    for (const name of g.picks) {
      if (seen.has(name)) problems.push(`${g.id}: 重复的菜名 ${name}`);
      seen.add(name);
      const dish = byName.get(name);
      if (!dish) {
        problems.push(`${g.id}: 「${name}」不在菜品库里`);
        continue;
      }
      if (!isDietSafe(dish, sc.conditions.diet)) problems.push(`${g.id}: 「${name}」违反忌口 ${sc.conditions.dietLabels.join('、')}`);
      if (!isBudgetSafe(dish, sc.conditions.budget)) problems.push(`${g.id}: 「${name}」超出预算 ${sc.conditions.budgetLabel}`);
    }
  }
  console.log(`场景 ${data.goldset.length} 个，已标注 ${filled.length} 个，总标注 ${filled.reduce((s, g) => s + g.picks.length, 0)} 道`);
  if (gaps.length > 0) {
    const names = [...new Set(gaps.map(g => g.name))];
    console.log(`需求缺口（想要但库里没有）：${gaps.length} 条 / ${names.length} 个不同菜名 —— ${names.join('、')}`);
    console.log('  ↑ 这不是错误，是菜品库的覆盖证据，可直接进技术文档的"已知局限"。');
  }
  if (problems.length === 0) {
    console.log('✅ gold set 校验通过：菜名都存在、硬约束都满足、数量都在 3–5 之间。');
  } else {
    console.log(`❌ 发现 ${problems.length} 个问题：`);
    for (const p of problems) console.log('   - ' + p);
    process.exitCode = 1;
  }
}

// ---------- --stats：gold set 自检统计（结论可直接进技术文档附录） ----------

function goldsetStats(dishes, scenarios) {
  const file = join(HERE, 'goldset.json');
  if (!existsSync(file)) {
    console.error('未找到 tools/eval/goldset.json');
    process.exitCode = 1;
    return;
  }
  const data = JSON.parse(readFileSync(file, 'utf8'));
  const byId = new Map(scenarios.map(s => [s.id, s]));
  const usage = new Map();
  const combos = new Map();
  const outside = [];
  let total = 0;
  let inReference = 0;
  const perScenario = [];

  for (const g of data.goldset) {
    const sc = byId.get(g.id);
    if (!sc || !Array.isArray(g.picks)) continue;
    const ref = new Set(referencePool(dishes, sc.conditions).map(d => d.name));
    let hit = 0;
    for (const name of g.picks) {
      total++;
      usage.set(name, (usage.get(name) || 0) + 1);
      if (ref.has(name)) {
        hit++;
        inReference++;
      } else {
        outside.push(`${g.id}「${name}」`);
      }
    }
    const key = [...g.picks].sort().join('|');
    if (!combos.has(key)) combos.set(key, []);
    combos.get(key).push(g.id);
    perScenario.push({ id: g.id, pool: ref.size, picks: g.picks.length, hit: hit });
  }

  const top = [...usage.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5);
  const dupCombos = [...combos.entries()].filter(([, ids]) => ids.length > 1);
  const pct = total === 0 ? 0 : Math.round((inReference / total) * 1000) / 10;

  console.log('=== gold set 统计 ===');
  console.log(`场景 ${data.goldset.length} 个 ｜ 标注 ${total} 条 ｜ 覆盖 ${usage.size} 个不同菜品`);
  console.log(`标注最集中的菜：${top.map(([n, c]) => `${n}(${c})`).join('、')}`);
  console.log(`标注落在参考池内：${inReference}/${total}（${pct}%）`);
  if (outside.length > 0) {
    console.log(`参考池外 ${outside.length} 条（不算错：可能是跨分类或比要求更慢，但值得回看是否笔误）：`);
    for (const o of outside) console.log('   - ' + o);
  }
  if (dupCombos.length > 0) {
    console.log(`存在 ${dupCombos.length} 组完全相同的 picks 组合（请确认不是复制粘贴）：`);
    for (const [, ids] of dupCombos) console.log('   - ' + ids.join(' / '));
  } else {
    console.log('无完全相同的 picks 组合 ✅（说明每个场景都是独立判断的）');
  }
  const narrow = perScenario.filter(s => s.pool < 3);
  if (narrow.length > 0) {
    console.log(`参考池不足 3 道的场景 ${narrow.length} 个（标注数应相应少于 3）：`);
    for (const n of narrow) console.log(`   - ${n.id}: 池 ${n.pool} 道，标了 ${n.picks} 道（池内 ${n.hit}）`);
  }
}

// ---------- main ----------

const dishes = loadDishes();
const scenarios = JSON.parse(readFileSync(join(HERE, 'scenarios.json'), 'utf8')).scenarios;

if (dishes.length === 0) {
  console.error('解析菜品库失败：0 道菜。请检查 LocalDishes_*.ets 的格式是否变化。');
  process.exit(1);
}

if (process.argv.includes('--check')) {
  checkGoldset(dishes, scenarios);
} else if (process.argv.includes('--stats')) {
  goldsetStats(dishes, scenarios);
} else {
  writeFileSync(join(HERE, 'worksheet.md'), buildWorksheet(dishes, scenarios), 'utf8');
  writeFileSync(join(HERE, 'goldset.template.json'), JSON.stringify(buildTemplate(dishes, scenarios), null, 2) + '\n', 'utf8');

  const sizes = scenarios.map(sc => ({ id: sc.id, legal: legalPool(dishes, sc.conditions).length, ref: referencePool(dishes, sc.conditions).length }));
  const refs = sizes.map(s => s.ref);
  console.log(`菜品库解析：${dishes.length} 道`);
  console.log(`已生成 worksheet.md（${scenarios.length} 个场景）与 goldset.template.json`);
  console.log(`参考池大小：最小 ${Math.min(...refs)}、最大 ${Math.max(...refs)}、平均 ${Math.round(refs.reduce((s, x) => s + x, 0) / refs.length)}`);
  const empty = sizes.filter(s => s.ref === 0);
  const tiny = sizes.filter(s => s.ref > 0 && s.ref < 3);
  if (empty.length) console.log(`⚠️ 参考池为空 ${empty.length} 个：${empty.map(s => s.id).join(', ')}（这些是"冲突必须触发"的用例）`);
  if (tiny.length) console.log(`ℹ️ 参考池不足 3 道 ${tiny.length} 个：${tiny.map(s => s.id + '(' + s.ref + ')').join(', ')}`);
  console.log('逐场景池大小：' + sizes.map(s => s.id + '=' + s.ref).join(' '));
}
