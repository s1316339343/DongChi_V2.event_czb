/**
 * run.mjs — A4 三方案对照评测
 *
 * 回答的问题（国赛评委必问的那一句）
 * ----------------------------------
 * "既然规则引擎就够了，你为什么要调大模型？"
 * 这个脚本用 40 个固定场景 × 3 个方案的数据表来回答，而不是靠描述。
 *
 * 三个方案
 * --------
 *   rule    纯本地规则打分（App 的降级路径，零 token）
 *   rerank  规则检索出 12 个候选 → 云端重排 → 四道闸门校验（App 的实际路径）
 *   llm     一次裸调用：把条件直接丢给模型，让它自由推荐（技术文档里描述的"早期实现"）
 *
 * 指标
 * ----
 *   recall@3     前 3 名命中 gold set 的比例（gold 3 道，故满分为 1.0）
 *   atLeast1     前 3 名里至少 1 道命中 gold 的场景占比
 *   违反率       返回菜品违反忌口/预算的比例
 *   幻觉率       返回菜名不在菜品库里的比例（只有 llm 臂可能 > 0）
 *   解析成功率   臂是否产出了可用结果
 *   P50 / P95    端到端延迟
 *
 * 用法
 * ----
 *   node tools/eval/run.mjs --limit 5                    # 先抽 5 个场景冒烟（不需要 Key）
 *   node tools/eval/run.mjs --arms rule                  # 只跑不需要 Key 的臂
 *   set DASHSCOPE_API_KEY=sk-xxx && node tools/eval/run.mjs   # 全量 40×3
 *   node tools/eval/run.mjs --model qwen-plus             # 换模型对比
 *
 * 产物：tools/eval/out/result.csv 与 tools/eval/out/summary.md
 */
import { writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import {
  EVAL_DIR, loadDishes, loadScenarios,
  scoreDishes, pickLocalTop3, buildCandidates,
  buildSystemPrompt, buildRerankPrompt, buildConditionsBlock,
  extractJsonObject, validateRerank, callChat, formOf, localPicks,
  isDietSafe, isBudgetSafe,
  RESULT_COUNT, DEFAULT_MODEL
} from './lib/kitchen.mjs';

// ==================== 参数 ====================

function arg(name, fallback = null) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const LIMIT = Number(arg('limit', '0')) || 0;
const DEBUG_ID = arg('debug', '');
const REPEAT = Math.max(1, Number(arg('repeat', '1')) || 1);
let ARMS = (arg('arms', DEBUG_ID ? 'rerank' : 'rule,rerank,llm')).split(',').map(s => s.trim()).filter(Boolean);
const MODEL = arg('model', DEFAULT_MODEL);
const API_KEY = arg('key', process.env.DASHSCOPE_API_KEY || '');
// 每次运行一个独立目录：此前固定写 out/，一次对照实验就把上一轮的 result.csv 覆盖掉了，
// 而 result.csv 是唯一能重算统计检验的原始数据。教训：原始数据必须按运行归档。
const TAG = arg('tag', '');
const STAMP = new Date().toISOString().replace(/[-:T]/g, '').slice(0, 14);
const OUT_DIR = join(EVAL_DIR, 'out', TAG || STAMP);

const NEEDS_KEY = ARMS.some(a => a === 'rerank' || a === 'llm');
if (NEEDS_KEY && API_KEY.trim() === '') {
  console.error('缺少 API Key：设置环境变量 DASHSCOPE_API_KEY，或传 --key sk-xxx。');
  console.error('（可先用 --arms rule 跑不需要 Key 的臂验证流程。）');
  process.exit(1);
}

// ==================== 数据 ====================

let dishes = loadDishes();
// 【实验用】菜品库的声明顺序是作者按"常见度"排的（醋溜白菜、蛋炒饭、清蒸鲈鱼…），
// 而 gold set 也是人按"常见"想出来的。于是纯规则臂在同分并列时靠文件顺序取前 N 名，
// 等于免费读到了一份人工热门度排名 —— 这是个必须排除的混杂因素。
// --dish-order name|reverse 可以把这份先验打掉，做一次公平对照。
const DISH_ORDER = arg('dish-order', 'file');
if (DISH_ORDER === 'name') {
  dishes = [...dishes].sort((x, y) => x.name.localeCompare(y.name, 'zh'));
} else if (DISH_ORDER === 'reverse') {
  dishes = [...dishes].reverse();
}
const byName = new Map(dishes.map(d => [d.name, d]));
let scenarios = loadScenarios();
if (DEBUG_ID) {
  scenarios = scenarios.filter(s => s.id.toLowerCase() === DEBUG_ID.toLowerCase());
  if (scenarios.length === 0) {
    console.error('未找到场景：' + DEBUG_ID + '（可用编号 S01–S60）');
    process.exit(1);
  }
}
if (LIMIT > 0) scenarios = scenarios.slice(0, LIMIT);

const goldFile = JSON.parse(
  (await import('node:fs')).readFileSync(join(EVAL_DIR, 'goldset.json'), 'utf8')
);
const goldById = new Map(goldFile.goldset.map(g => [g.id, g.picks || []]));

// ==================== 三个方案 ====================

class ArmError extends Error {}

async function armRule(conditions, priority) {
  const started = Date.now();
  const scored = scoreDishes(dishes, conditions, priority);
  const items = localPicks(scored, conditions);
  const names = items.map(i => i.name);
  // 顺带算出候选窗口：候选覆盖率是"检索层"的属性，与是否调模型无关，
  // 因此纯规则臂也能（免费地）量出重排的理论上限。
  const candidateNames = buildCandidates(scored, conditions).map(c => c.name);
  return { names, items, candidateNames, latencyMs: Date.now() - started, tokens: 0, dropped: null, failReason: '' };
}

async function armRerank(conditions, priority, userNote) {
  const started = Date.now();
  const scored = scoreDishes(dishes, conditions, priority);
  const candidates = buildCandidates(scored, conditions);
  const candidateNames = candidates.map(c => c.name);
  const systemPrompt = buildSystemPrompt();
  const userPrompt = buildRerankPrompt(conditions, candidates, userNote);
  // --debug 时把整条链路的原文留下：先看模型到底怎么答，再决定改 prompt
  const trace = DEBUG_ID ? { systemPrompt, userPrompt, candidateNames, attempts: [] } : null;

  let tokens = 0;
  let lastErr = '';
  // 与 App 一致：失败后降温重试一次，仍失败则回退本地排序
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await callWithRetry({
        apiKey: API_KEY, model: MODEL, systemPrompt, userPrompt,
        temperature: attempt === 0 ? 0.3 : 0.1
      });
      tokens += res.tokens || 0;
      const json = extractJsonObject(res.content);
      if (trace) {
        trace.attempts.push({
          attempt: attempt + 1,
          temperature: attempt === 0 ? 0.3 : 0.1,
          raw: res.content, json: json, items: null, dropped: null
        });
      }
      if (json === '') {
        lastErr = '返回内容不是合法 JSON';
        continue;
      }
      const payload = JSON.parse(json);
      const { items, dropped } = validateRerank(payload, candidateNames, conditions);
      if (trace) {
        const last = trace.attempts[trace.attempts.length - 1];
        last.items = items;
        last.dropped = dropped;
      }
      if (items.length === 0) {
        lastErr = '返回结果未通过约束校验';
        continue;
      }
      return {
        names: items.map(i => i.name),
        items,
        candidateNames,
        latencyMs: Date.now() - started,
        tokens,
        dropped,
        failReason: '',
        trace
      };
    } catch (err) {
      lastErr = err.message || String(err);
      if (trace) {
        trace.attempts.push({ attempt: attempt + 1, temperature: attempt === 0 ? 0.3 : 0.1, error: lastErr });
      }
      if (err.status === 401 || err.status === 403) break; // 认证类错误重试无意义
    }
  }
  // 降级：本地排序兜底（与 App 的六条降级路径一致）
  const names = pickLocalTop3(scored, conditions);
  return {
    names,
    candidateNames,
    latencyMs: Date.now() - started,
    tokens,
    dropped: null,
    failReason: lastErr,
    fellBack: true,
    trace
  };
}

/** --debug：把一次调用里"模型看到什么、答了什么、被闸门怎么处理"全部打出来 */
function dumpTrace(sc, result) {
  const t = result.trace;
  if (!t) return;
  const line = (s = '') => console.log(s);
  const gold = new Set(goldById.get(sc.id) || []);
  line('');
  line('='.repeat(78));
  line(`DEBUG ${sc.id} · ${sc.title}`);
  line(`条件：${sc.conditions.categoryName} / ${sc.conditions.timeLabel} / ${sc.conditions.budgetLabel}` +
    ` / 忌口 ${sc.conditions.dietLabels.join('、') || '无'}` +
    (sc.userNote ? ` / 补充：${sc.userNote}` : ''));
  line(`gold set：${[...gold].join('、')}`);
  line('='.repeat(78));
  line('');
  line('--- 送给模型的 12 个候选（按本地得分降序，标 T 的表示在 gold 里）---');
  t.candidateNames.forEach((n, i) => line(`  ${String(i + 1).padStart(2)}. ${n}${gold.has(n) ? '  ← T' : ''}`));
  line('');
  line('--- SYSTEM PROMPT ---');
  line(t.systemPrompt);
  line('');
  line('--- USER PROMPT ---');
  line(t.userPrompt);
  line('');
  for (const a of t.attempts) {
    line(`--- 第 ${a.attempt} 次调用（temperature=${a.temperature}）---`);
    if (a.error) {
      line('  调用异常：' + a.error);
      line('');
      continue;
    }
    line('模型原始输出：');
    line(a.raw);
    line('');
    if (a.dropped) {
      line(`闸门判定：保留 ${a.items ? a.items.length : 0} 条 | 丢幻觉 ${a.dropped.hallucination}` +
        ` | 丢违忌口 ${a.dropped.dietBlocked} | 丢重复 ${a.dropped.dup}`);
      if (a.items && a.items.length) {
        a.items.forEach((it, i) => line(`  ${i + 1}. ${it.name}（${it.score}）${it.reason}`));
      }
    } else if (a.json === '') {
      line('  无法提取 JSON');
    }
    line('');
  }
  line(`最终返回：${JSON.stringify(result.names)}${result.fellBack ? '（已降级到本地）' : ''}`);
  line('='.repeat(78));
}

/** 一次裸调用：不给候选清单，让模型自由推荐（"早期实现"的对照组） */
async function armLlmOnly(conditions, priority, userNote) {
  const started = Date.now();
  const systemPrompt = '你是资深美食顾问。根据用户给出的条件，直接推荐 ' + RESULT_COUNT +
    ' 道最适合的菜。严格输出 JSON：{"items":[{"name":"菜名","score":90,"reason":"理由"}]}，' +
    '不要输出任何解释文字，不要用 markdown 代码块包裹。' +
    'score 是 0-100 的整数，表示适合程度；理由不超过 30 个字。';
  const lines = buildConditionsBlock(conditions, userNote);
  lines.push('');
  lines.push('请直接推荐 ' + RESULT_COUNT + ' 道菜，按适合程度从高到低输出 JSON。');
  const userPrompt = lines.join('\n');

  try {
    const res = await callWithRetry({
      apiKey: API_KEY, model: MODEL, systemPrompt, userPrompt, temperature: 0.3
    });
    const json = extractJsonObject(res.content);
    if (json === '') {
      return { names: [], latencyMs: Date.now() - started, tokens: res.tokens || 0, dropped: null, failReason: '返回内容不是合法 JSON' };
    }
    const payload = JSON.parse(json);
    const items = Array.isArray(payload.items) ? payload.items : [];
    const picked = items
      .map(i => ({ name: i && i.name ? String(i.name).trim() : '', reason: i && i.reason ? String(i.reason) : '' }))
      .filter(x => x.name !== '')
      .slice(0, RESULT_COUNT);
    return {
      names: picked.map(x => x.name),
      items: picked,
      latencyMs: Date.now() - started,
      tokens: res.tokens || 0,
      dropped: null,
      // S14 修复：原来写的是 names.length，而 names 变量不存在 ——
      // 每次解析成功后都抛 ReferenceError 被外层 catch 吞掉，导致 llm 臂全量记为「解析失败」。
      failReason: picked.length === 0 ? '未返回任何菜名' : ''
    };
  } catch (err) {
    return { names: [], latencyMs: Date.now() - started, tokens: 0, dropped: null, failReason: err.message || String(err) };
  }
}

async function callWithRetry(opts) {
  for (let i = 0; i < 2; i++) {
    try {
      return await callChat(opts);
    } catch (err) {
      if (err.status === 429 && i === 0) {
        await new Promise(r => setTimeout(r, 2000));
        continue;
      }
      throw err;
    }
  }
}

// ==================== 指标 ====================

function evaluate(names, conditions, gold) {
  const goldSet = new Set(gold);
  const hits = names.filter(n => goldSet.has(n)).length;
  let violations = 0;
  let hallucinated = 0;
  for (const name of names) {
    const dish = byName.get(name);
    if (!dish) {
      hallucinated++;
      continue;
    }
    if (!isDietSafe(dish, conditions.diet) || !isBudgetSafe(dish, conditions.budget)) {
      violations++;
    }
  }
  return {
    hits,
    recall: gold.length === 0 ? 0 : hits / gold.length,
    goldTotal: gold.length,
    atLeast1: gold.length === 0 ? false : hits > 0,
    violations,
    hallucinated,
    returned: names.length,
    // 多样性：返回的菜里有多少种不同形态（菜名结尾）。3 道汤 = 1，一道汤一道菜一道主食 = 3。
    uniqForms: new Set(names.map(formOf)).size,
    ok: names.length > 0
  };
}

/**
 * A7′：理由相关性（自动、可复算，替代两人盲评）
 *
 * 判据：这条理由有没有落到**具体信息**上，而不是空话。命中任一即算 1：
 *   ① 冰箱里的某个食材名（"你家里有鸡蛋"）
 *   ② 这道菜自己要用的某个食材名（"只需补买紫菜"——它同时说明了与用户库存的差距）
 *   ③ 忌口词  ④ 具体数字（N 分钟 / N 元）  ⑤ 人数词（两个人 / 一个人 …）
 *   ⑥ 补充说明里的任意两字片段
 *
 * ②是必须包含的：规则臂的模板句正是靠"补买 X"落到具体的，若把它判成 0，
 * 这个指标就变成了"夸模型"，而不是"比理由质量"。
 *
 * 为什么用这套判据：规则臂的理由是模板句，重排臂是模型写的。
 * 模板句在"家里没食材"的场景里只会说"只需基础调料"，而模型会写"你只有 10 分钟，这道 8 分钟能好"。
 * 这个差异是客观的、可机器判定的，比两个人打 1–5 分更可复算。
 */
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
  if (/[0-9]+\s*(分钟|分钟|元|块)/.test(r)) return 1;
  if (/(两个人|俩人|两人|一个人|一人|三口|全家)/.test(r)) return 1;
  if (userNote) {
    const clean = String(userNote).replace(/[\s，。、！？,.!?]/g, '');
    for (let i = 0; i + 2 <= clean.length; i++) {
      const gram = clean.slice(i, i + 2);
      if (gram && r.indexOf(gram) >= 0) return 1;
    }
  }
  return 0;
}

function percentile(values, p) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((a, b) => a - b);
  const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1));
  return sorted[idx];
}

const round = (v, d = 3) => Math.round(v * 10 ** d) / 10 ** d;

// ==================== 主循环 ====================

const rows = [];

for (let rep = 0; rep < REPEAT; rep++) {
  if (REPEAT > 1) console.log(`\n--- 第 ${rep + 1}/${REPEAT} 轮 ---`);
  for (const sc of scenarios) {
    const conditions = sc.conditions;
    const gold = goldById.get(sc.id) || [];
    const userNote = sc.userNote || '';

    for (const arm of ARMS) {
      let result;
      try {
        if (arm === 'rule') result = await armRule(conditions, sc.priority);
        else if (arm === 'rerank') result = await armRerank(conditions, sc.priority, userNote);
        else if (arm === 'llm') result = await armLlmOnly(conditions, sc.priority, userNote);
        else throw new ArmError('未知方案：' + arm);
      } catch (err) {
        result = { names: [], latencyMs: 0, tokens: 0, dropped: null, failReason: err.message || String(err) };
      }

      if (DEBUG_ID && arm === 'rerank') dumpTrace(sc, result);

      const m = evaluate(result.names, conditions, gold);
    // A7′：返回的每道菜，理由是否引用了用户给过的具体信息
    const withReason = Array.isArray(result.items) ? result.items : [];
    const cited = withReason.filter(it => citesConcreteEvidence(it.reason, conditions, userNote, it.name)).length;
    const reasonCites = withReason.length === 0 ? 0 : cited / withReason.length;
    // 候选覆盖率：gold 有多少进了送给模型的 12 个候选。
    // 这是重排臂的**理论上限**——重排只能在候选内排序，没进的菜再聪明也选不出来。
    // 把"检索没召回"与"重排选错"分开，是这条评测能自证的关键。
    let goldInCandidates = null;
    if (Array.isArray(result.candidateNames)) {
      const cand = new Set(result.candidateNames);
      // S7：无 gold 的场景不参与覆盖率——否则会以 0 分拉低均值
      goldInCandidates = gold.length === 0 ? null : gold.filter(n => cand.has(n)).length / gold.length;
    }
    rows.push({
      id: sc.id,
      rep: rep + 1,
      arm,
      top1: result.names[0] || '',
      top2: result.names[1] || '',
      top3: result.names[2] || '',
      recall: round(m.recall),
      goldTotal: m.goldTotal,
      hits: m.hits,
      atLeast1: m.atLeast1 ? 1 : 0,
      uniqForms: m.uniqForms,
      reasonCites: round(reasonCites),
      violations: m.violations,
      hallucinated: m.hallucinated,
      ok: m.ok ? 1 : 0,
      latencyMs: result.latencyMs,
      tokens: result.tokens || 0,
      fellBack: result.fellBack ? 1 : 0,
      goldInCandidates: goldInCandidates === null ? '' : round(goldInCandidates),
      droppedHallucination: result.dropped ? result.dropped.hallucination : 0,
      droppedDiet: result.dropped ? result.dropped.dietBlocked : 0,
      failReason: result.failReason || ''
    });

    const tag = result.fellBack ? ' (降级)' : '';
    console.log(
      `  ${sc.id} ${arm.padEnd(6)} recall=${m.recall.toFixed(2)} 命中${m.hits}/${gold.length}` +
      ` 违反${m.violations} 幻觉${m.hallucinated} ${result.latencyMs}ms${tag}`
    );
    }
  }
}

// ==================== 输出 ====================

mkdirSync(OUT_DIR, { recursive: true });

const header = ['scenario', 'rep', 'arm', 'top1', 'top2', 'top3', 'hits', 'recall', 'gold_in_candidates', 'at_least_1', 'uniq_forms', 'reason_cites',
  'violations', 'hallucinated', 'ok', 'latency_ms', 'tokens', 'fell_back',
  'dropped_hallucination', 'dropped_diet', 'fail_reason'];
const csvLines = [header.join(',')];
for (const r of rows) {
  const cells = [r.id, r.rep, r.arm, r.top1, r.top2, r.top3, r.hits, r.recall, r.goldInCandidates, r.atLeast1, r.uniqForms, r.reasonCites,
    r.violations, r.hallucinated, r.ok, r.latencyMs, r.tokens, r.fellBack,
    r.droppedHallucination, r.droppedDiet, r.failReason]
    .map(v => {
      const s = String(v === undefined || v === null ? '' : v);
      return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
    });
  csvLines.push(cells.join(','));
}
writeFileSync(join(OUT_DIR, 'result.csv'), '\ufeff' + csvLines.join('\n') + '\n', 'utf8');

const summary = [];
summary.push('# A4 三方案对照评测');
summary.push('');
summary.push(`场景 ${scenarios.length} 个 ｜ 方案 ${ARMS.join(' / ')} ｜ 模型 ${MODEL} ｜ 菜品库 ${dishes.length} 道 ｜ 重复 ${REPEAT} 次`);
summary.push('');
if (REPEAT === 1 && ARMS.some(a => a !== 'rule')) {
  summary.push('> ⚠️ 本次只跑了 1 轮。带模型的臂使用 temperature=0.3，实测两次运行的 rerank recall@3 为 0.100 / 0.067，');
  summary.push('> 单次数字不足以支撑结论，正式结论请用 `--repeat 3` 重跑。');
  summary.push('');
}
summary.push('| 方案 | 解析成功率 | recall@3 均值 | 候选覆盖率（上限） | 至少命中 1 道 | 平均形态数(满3) | 理由引用具体证据 | 违反率 | 幻觉率 | P50 | P95 | 平均 tokens |');
summary.push('|---|---|---|---|---|---|---|---|---|---|---|---|');

const agg = {};
for (const arm of ARMS) {
  const rs = rows.filter(r => r.arm === arm);
  if (rs.length === 0) continue;
  const returned = rs.reduce((s, r) => s + 3, 0);
  const violations = rs.reduce((s, r) => s + r.violations, 0);
  const hallucinated = rs.reduce((s, r) => s + r.hallucinated, 0);
  const lat = rs.map(r => r.latencyMs);
  const cov = rs.filter(r => r.goldInCandidates !== '');
  agg[arm] = {
    okRate: rs.filter(r => r.ok).length / rs.length,
    // S7：只在有人工标注的场景上算 recall；无 gold 的场景仍参与其他指标
    recall: (() => {
      const withGold = rs.filter(r => r.goldTotal > 0);
      return withGold.length === 0 ? 0 : withGold.reduce((s, r) => s + r.recall, 0) / withGold.length;
    })(),
    recallN: rs.filter(r => r.goldTotal > 0).length,
    coverage: cov.length === 0 ? null : cov.reduce((s, r) => s + r.goldInCandidates, 0) / cov.length,
    atLeast1: (() => {
      const withGold = rs.filter(r => r.goldTotal > 0);
      return withGold.length === 0 ? 0 : withGold.filter(r => r.atLeast1).length / withGold.length;
    })(),
    uniqForms: rs.reduce((s, r) => s + (r.uniqForms || 0), 0) / rs.length,
    reasonCites: rs.reduce((s, r) => s + (r.reasonCites || 0), 0) / rs.length,
    violationRate: violations / returned,
    hallucinationRate: hallucinated / returned,
    p50: percentile(lat, 50),
    p95: percentile(lat, 95),
    tokens: rs.reduce((s, r) => s + r.tokens, 0) / rs.length,
    fallbacks: rs.filter(r => r.fellBack).length,
    droppedHallucination: rs.reduce((s, r) => s + r.droppedHallucination, 0),
    droppedDiet: rs.reduce((s, r) => s + r.droppedDiet, 0)
  };
  const a = agg[arm];
  const covText = a.coverage === null ? '—' : a.coverage.toFixed(3);
  // 多次重复时，额外给出每一轮的总体 recall，暴露 run-to-run 波动
  let repText = '';
  if (REPEAT > 1) {
    const perRep = [];
    for (let r = 1; r <= REPEAT; r++) {
      const rr = rs.filter(x => x.rep === r);
      perRep.push(rr.reduce((s, x) => s + x.recall, 0) / rr.length);
    }
    repText = `（${perRep.map(v => v.toFixed(3)).join(' / ')}）`;
  }
  summary.push(`| ${arm} | ${(a.okRate * 100).toFixed(0)}% | ${a.recall.toFixed(3)}${repText} | ${covText} | ` +
    `${(a.atLeast1 * 100).toFixed(0)}% | ${a.uniqForms.toFixed(2)} | ${a.reasonCites.toFixed(2)} | ${(a.violationRate * 100).toFixed(1)}% | ` +
    `${(a.hallucinationRate * 100).toFixed(1)}% | ${a.p50}ms | ${a.p95}ms | ${Math.round(a.tokens)} |`);
}

summary.push('');
if (agg.rule) {
  summary.push(`> recall@3 只在**有人工标注**的 ${agg.rule.recallN} 个场景上统计；` +
    `其余 ${scenarios.length - agg.rule.recallN} 个场景（真实用户条件）无人工 gold，` +
    `只参与硬约束违反率、幻觉率、形态数与延迟，**不参与 recall**。`);
}
summary.push('');
summary.push('## 自动结论');
summary.push('');
if (agg.rerank && agg.rerank.coverage !== null) {
  summary.push(`- **重排的理论上限**：gold 进入 12 个候选的比例为 ${agg.rerank.coverage.toFixed(3)}，` +
    `而实际 recall@3 为 ${agg.rerank.recall.toFixed(3)}。` +
    `两者之差说明瓶颈在哪：如果上限高而实际低，问题在"重排选错"；如果上限本身就低，问题在"检索没召回"，` +
    `此时提升重排模型是没有用的。`);
}
if (agg.rule && agg.rerank) {
  const d = agg.rerank.recall - agg.rule.recall;
  const sign = d >= 0 ? '+' : '';
  summary.push(`- 重排相对纯规则：recall@3 ${agg.rule.recall.toFixed(3)} → ${agg.rerank.recall.toFixed(3)}` +
    `（${sign}${d.toFixed(3)}），代价是 P50 延迟 +${Math.max(0, agg.rerank.p50 - agg.rule.p50)}ms、` +
    `平均 ${Math.round(agg.rerank.tokens)} tokens。`);
  summary.push(`- 重排臂在 ${agg.rerank.fallbacks}/${scenarios.length} 个场景触发降级（本地兜底），说明降级路径真实可走。`);
}
if (agg.llm) {
  summary.push(`- 裸调用臂：幻觉率 ${(agg.llm.hallucinationRate * 100).toFixed(1)}%、` +
    `违反率 ${(agg.llm.violationRate * 100).toFixed(1)}%，recall@3 ${agg.llm.recall.toFixed(3)}。`);
  if (agg.rerank) {
    const d = agg.rerank.recall - agg.llm.recall;
    summary.push(`- 重排 vs 裸调用：recall@3 差 ${d >= 0 ? '+' : ''}${d.toFixed(3)}；` +
      `裸调用的违反率与幻觉率由它自己承担，重排臂在闸门处拦下了 ` +
      `${agg.rerank.droppedHallucination} 个越界菜名、${agg.rerank.droppedDiet} 个违规菜名。`);
  }
}
summary.push('');
summary.push('> 注意：gold set 允许跨分类标注（分类在本项目是打分权重而非硬过滤），');
summary.push('> 因此 recall@3 的绝对值会被同时拉低，不应与其他项目的命中率横向比较。');
summary.push('>');
summary.push('> 另一个必须说明的局限：gold 每场景只有 3 道，top-3 只要错 1 道 recall 就从 1.0 掉到 0.67。');
summary.push('> 单点绝对值的噪声很大，正确用法是**看方案间的相对差异**（同一批 gold、同一批场景），而不是看绝对高低。');

writeFileSync(join(OUT_DIR, 'summary.md'), summary.join('\n') + '\n', 'utf8');
// 自动归档一份到 results/（该目录入库，评委会核对时不必复跑消耗额度）
try {
  const resultsDir = join(EVAL_DIR, 'results');
  mkdirSync(resultsDir, { recursive: true });
  const stem = STAMP + '-' + (TAG || [ARMS.join('+'), REPEAT + 'rep'].join('-'));
  writeFileSync(join(resultsDir, stem + '.md'), summary.join('\n') + '\n', 'utf8');
  writeFileSync(join(resultsDir, stem + '.csv'), '\ufeff' + csvLines.join('\n') + '\n', 'utf8');
  console.log('已归档：tools/eval/results/' + stem + '.md / .csv');
} catch (e) {
  console.error('归档失败（不影响本次结果）：' + e.message);
}

console.log('');
console.log(summary.join('\n'));
console.log('');
console.log(`已写出：${join(OUT_DIR, 'result.csv')} 与 ${join(OUT_DIR, 'summary.md')}`);
