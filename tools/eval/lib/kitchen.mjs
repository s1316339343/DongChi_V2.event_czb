/**
 * kitchen.mjs — 评测内核（Node 侧的"同一套规则"）
 *
 * 为什么要用 JS 重写一遍 ArkTS 的逻辑
 * ----------------------------------
 * 评测要跑 40 场景 × 3 方案 = 120 次，不能每次都启动鸿蒙模拟器；而如果评测用的规则
 * 跟 App 里的规则不是同一套，评测结论就毫无意义。所以这里的每一项都**逐行对应**源码：
 *
 *   本文件                      对应源码
 *   parseDishes                 LocalDishes_*.ets 的数组字面量
 *   legalPool / referencePool    RecommendService.retrieveCandidates 的硬约束段
 *   scoreDishes                 同上（权重与三个优先级分支）
 *   pickLocalTop3               RecommendService.pickAndExplain（offset 固定为 0）
 *   buildSystemPrompt           CloudAiService.buildSystemPrompt
 *   buildRerankPrompt           CloudAiService.buildRerankPrompt
 *   extractJsonObject           CloudAiService.extractJsonObject（括号配对扫描）
 *   validateRerank              CloudAiService.validateRerank（四道闸门）
 *
 * 唯一的刻意差异：pickLocalTop3 的偏移量固定为 0（只评"第一批推荐"），
 * 否则同一个场景每次跑出来的结果都不一样，评测不可复现。
 */
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const HERE = dirname(fileURLToPath(import.meta.url));
export const EVAL_DIR = join(HERE, '..');
export const ROOT = join(EVAL_DIR, '..', '..');
const ETS_DIR = join(ROOT, 'entry', 'src', 'main', 'ets', 'service');

export const CATEGORY_NAMES = ['家常清淡', '重口过瘾', '健康轻食', '快餐速食'];
export const TIME_LABELS = ['10分钟搞定', '30分钟', '1小时以上'];
export const BUDGET_LABELS = ['10元以内', '20元以内', '50元以内', '不设限'];
export const DIET_LABELS = ['不吃辣', '不吃香菜', '不吃海鲜', '素食'];

export const RESULT_COUNT = 3;
export const MAX_RERANK_CANDIDATES = 12;
export const MAX_REASON_LEN = 40;
export const DEFAULT_MODEL = 'qwen-flash';
export const DEFAULT_BASE_URL = 'https://dashscope.aliyuncs.com/compatible-mode/v1';

/**
 * 菜品形态：按菜名结尾判定（结尾比包含更可靠——「干锅手撕包菜」结尾是"菜"，
 * 不会被误判成"包子"这一类）。
 * 用途有两个：① 候选窗口的同形态配额；② 评测里的多样性指标。
 */
const FORM_SUFFIXES = ['沙拉', '汤', '粥', '面', '饭', '饼', '饺', '包', '粉', '锅', '卷', '串'];
export const FORM_QUOTA = 2;

export function formOf(name) {
  for (const suffix of FORM_SUFFIXES) {
    if (name.endsWith(suffix)) return suffix;
  }
  return '其他';
}

// ==================== 菜品库解析 ====================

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
    return splitTopLevel(v.slice(1, v.lastIndexOf(']')), ',').map(parseValue);
  }
  if (v.startsWith("'") || v.startsWith('"')) return v.slice(1, -1);
  if (v === 'true') return true;
  if (v === 'false') return false;
  const n = Number(v);
  return Number.isNaN(n) ? v : n;
}

function parseShard(fileName) {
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

let cachedDishes = null;

/** 读取四个分片并合并（与 LocalDishes.ets 的 concat 等价） */
export function loadDishes() {
  if (cachedDishes !== null) return cachedDishes;
  const all = [];
  for (const shard of ['LocalDishes_0.ets', 'LocalDishes_1.ets', 'LocalDishes_2.ets', 'LocalDishes_3.ets']) {
    all.push(...parseShard(shard));
  }
  cachedDishes = all;
  return all;
}

export function loadScenarios() {
  return JSON.parse(readFileSync(join(EVAL_DIR, 'scenarios.json'), 'utf8')).scenarios;
}

// ==================== 硬约束（对应 retrieveCandidates 前段） ====================

export function isDietSafe(dish, diet) {
  if (diet.includes(0) && dish.isSpicy) return false;
  if (diet.includes(1) && dish.hasCoriander) return false;
  if (diet.includes(2) && dish.isSeafood) return false;
  if (diet.includes(3) && !dish.isVegetarian) return false;
  return true;
}

export function isBudgetSafe(dish, budget) {
  return budget < 0 || dish.budgetRank <= budget;
}

export function legalPool(dishes, conditions) {
  return dishes
    .filter(d => isDietSafe(d, conditions.diet) && isBudgetSafe(d, conditions.budget))
    .sort((a, b) => (a.category - b.category) || a.name.localeCompare(b.name, 'zh'));
}

/** 仅供标注工作纸使用的"呈现收窄"：同分类 + 不慢于要求 */
export function referencePool(dishes, conditions) {
  return legalPool(dishes, conditions).filter(d => {
    if (d.category !== conditions.category) return false;
    if (conditions.time >= 0 && d.timeRank > conditions.time) return false;
    return true;
  });
}

// ==================== 本地打分（对应 retrieveCandidates 打分段） ====================

export function ingredientMatchRate(required, userIngredients) {
  if (required.length === 0) return 1;
  if (userIngredients.length === 0) return 0;
  let match = 0;
  for (const req of required) {
    if (userIngredients.indexOf(req) >= 0) match++;
  }
  return match / required.length;
}

export function scoreDishes(dishes, conditions, priority = 'balanced') {
  const { category, time, budget, ingredients, hasNoIngredients } = conditions;

  let weightCategory = 40;
  let weightTime = 30;
  let weightBudget = 30;
  let weightIngredient = 30;
  if (priority === 'time_budget') {
    weightCategory = 20;
    weightTime = 60;
    weightBudget = 60;
    weightIngredient = 5;
  } else if (priority === 'ingredients') {
    weightCategory = 20;
    weightTime = 5;
    weightBudget = 5;
    weightIngredient = 100;
  }

  const scored = dishes
    .filter(d => isDietSafe(d, conditions.diet) && isBudgetSafe(d, conditions.budget))
    .map(dish => {
      let score = 0;
      score += dish.category === category ? weightCategory : Math.round(weightCategory * 0.25);

      if (time < 0) score += weightTime;
      else if (dish.timeRank === time) score += weightTime;
      else if (dish.timeRank < time) score += Math.round(weightTime * 0.5);
      else score += Math.round(weightTime * 0.15);

      if (budget < 0) score += weightBudget;
      else if (dish.budgetRank <= budget) score += weightBudget;
      else score += Math.round(weightBudget * 0.15);

      const matchRate = hasNoIngredients
        ? 0
        : ingredientMatchRate(dish.requiredIngredients, ingredients);
      score += Math.round(matchRate * weightIngredient);

      if (priority === 'time_budget' && time >= 0 && budget >= 0) {
        if (dish.timeRank < time) score += (time - dish.timeRank) * 20;
        if (dish.budgetRank < budget) score += (budget - dish.budgetRank) * 15;
      } else if (priority === 'ingredients') {
        if (!hasNoIngredients && matchRate >= 1) score += 40;
        else if (matchRate >= 0.75) score += 15;
        if (hasNoIngredients) {
          score += Math.max(0, (10 - dish.requiredIngredients.length)) * 5;
        }
      } else if (priority === 'balanced') {
        let good = 0;
        if (dish.category === category) good++;
        if (dish.timeRank <= time || time < 0) good++;
        if (dish.budgetRank <= budget || budget < 0) good++;
        if (matchRate >= 0.6) good++;
        if (good >= 3) score += 25;
        if (good >= 4) score += 15;
      }
      // profile 固定为 null：评测不掺入个性化偏好，否则三个方案无法公平比较

      return { dish, score, matchRate };
    });

  // 【修复 v2】确定性 tie-break。
  // 修复前的真实情况：同分时 sort 的稳定性让顺序等于「文件里谁靠前」，实测最高分并列
  // 中位数 23 道、最多 131 道。第一版修复加了"同分取更便宜的"，实测把 recall 从 0.133
  // 压到 0.042 —— 因为菜品库的声明顺序是作者按常见度排的（醋溜白菜、蛋炒饭、清蒸鲈鱼…），
  // 而"便宜"并不是"想吃"的好代理。
  // 现在只加一条真正有语义的依据：同分时优先食材更齐的；其余保持原有顺序
  // （稳定排序，等于保留人工排列的常见度优先级）。
  scored.sort((a, b) => {
    if (b.score !== a.score) return b.score - a.score;
    return b.matchRate - a.matchRate;
  });
  return scored;
}

/** 对应 pickAndExplain：优先同分类，不足再补其他分类，offset 固定 0 */
export function pickLocalTop3(scored, conditions) {
  const selected = [];
  const used = new Set();

  const pickUnique = (predicate, count) => {
    let eligible = 0;
    for (const s of scored) if (predicate(s.dish)) eligible++;
    if (eligible === 0) return;
    for (const s of scored) {
      if (selected.length >= count) break;
      const dish = s.dish;
      if (!predicate(dish)) continue;
      if (used.has(dish.name)) continue;
      used.add(dish.name);
      selected.push(dish);
    }
  };

  pickUnique(d => d.category === conditions.category, 5);
  pickUnique(d => d.category !== conditions.category, 5);

  if (selected.length < 3) {
    for (const s of scored) {
      if (selected.length >= 3) break;
      if (used.has(s.dish.name)) continue;
      used.add(s.dish.name);
      selected.push(s.dish);
    }
  }
  return selected.slice(0, RESULT_COUNT).map(d => d.name);
}

/** 对应 toCandidateList：送给模型的精简候选（offset 固定 0） */
export function buildCandidates(scored, conditions) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const picked = [];
  const used = new Set();
  const perForm = new Map();

  // 【修复】同形态配额。
  // 修复前：直接取分数的前 12 名。同分类 + 同时间档 + 同预算档的菜分数完全相同，
  // 于是 12 个候选里可能挤进 4 道排骨汤、2 道鸡汤（S19 实测），模型再想挑多样化也挑不出来。
  // 修复后：按菜名末尾的形态词分组，每组最多 2 道，再按分数顺序补足到 12。
  const push = (item) => {
    if (used.has(item.dish.name)) return;
    used.add(item.dish.name);
    picked.push(item);
  };

  for (const item of scored) {
    if (picked.length >= limit) break;
    const form = formOf(item.dish.name);
    const cur = perForm.get(form) || 0;
    if (form !== '其他' && cur >= FORM_QUOTA) continue;
    perForm.set(form, cur + 1);
    push(item);
  }

  const list = [];
  for (let i = 0; i < picked.length; i++) {
    const { dish, score } = picked[i];
    let owned = 0;
    if (!conditions.hasNoIngredients) {
      for (const req of dish.requiredIngredients) {
        if (conditions.ingredients.indexOf(req) >= 0) owned++;
      }
    }
    list.push({
      name: dish.name,
      category: CATEGORY_NAMES[dish.category] || '',
      cookTime: dish.cookTime,
      cookCost: dish.cookCost,
      deliveryTime: dish.deliveryTime,
      deliveryCost: dish.deliveryCost,
      requiredIngredients: dish.requiredIngredients,
      ownedCount: owned,
      localScore: score
    });
  }
  return list;
}

// ==================== 提示词（逐字对齐 CloudAiService） ====================

export function buildSystemPrompt() {
  return '你是「懂吃」App 的资深美食顾问。' +
    '用户会给你一份【已经通过硬性约束筛选的候选菜品清单】，' +
    '你的任务是在这个清单内部排序，挑出最适合该用户当下处境的若干道菜，并为每道菜写一句有针对性的推荐理由。\n\n' +
    '必须遵守的规则：\n' +
    '1. 只能从候选清单里选，禁止引入清单之外的任何菜名，禁止编造菜名。\n' +
    '2. 推荐理由要结合用户的具体处境（几人吃、冰箱里已有什么、时间是否紧张、预算是否敏感），' +
    '不要说"营养美味""强烈推荐"这类空话。\n' +
    '3. 理由不超过 30 个字，直接给出判断依据，不要重复菜名。\n' +
    '4. 严格输出 JSON，不要输出任何解释文字、不要用 markdown 代码块包裹。\n' +
    '5. 三道菜必须是不同形态的：不能给三道汤、三道面、三道饭。' +
    '若候选里同类偏多，请主动跨类挑选（例如一道汤 + 一道炒菜 + 一道主食）。\n' +
    '6. 候选清单已按"本地综合得分"从高到低排列。' +
    '在用户处境没有提供明确相反信号时（例如他没说"完全不想动手"），' +
    '不要大幅下调排在前面的候选；如果你确实要下调，必须在理由里说明依据。\n\n' +
    '输出格式：{"items":[{"name":"菜名","score":92,"reason":"理由"}]}\n' +
    'score 是 0-100 的整数，表示"在当前处境下这道菜的适合程度"。';
}

export function buildConditionsBlock(conditions, userNote) {
  const lines = [];
  lines.push('【用户条件】');
  lines.push('- 口味方向：' + conditions.categoryName);
  lines.push('- 时间预算：' + (conditions.time >= 0 ? conditions.timeLabel : '不限'));
  lines.push('- 花费预算：' + (conditions.budget >= 0 ? conditions.budgetLabel : '不限'));
  lines.push('- 忌口限制：' + (conditions.dietLabels.length > 0 ? conditions.dietLabels.join('、') : '无'));
  if (conditions.hasNoIngredients) {
    lines.push('- 家里食材：完全没有食材，需要从零采购');
  } else if (conditions.ingredients.length > 0) {
    lines.push('- 家里现有食材：' + conditions.ingredients.join('、'));
  } else {
    lines.push('- 家里食材：未登记');
  }
  if (userNote && userNote.trim().length > 0) {
    lines.push('- 用户补充说明：' + userNote.trim());
  }
  return lines;
}

export function buildRerankPrompt(conditions, candidates, userNote) {
  const lines = buildConditionsBlock(conditions, userNote);
  lines.push('');
  lines.push('【候选菜品清单】（只能从这里选，共 ' + candidates.length + ' 道）');
  candidates.forEach((c, i) => {
    let line = (i + 1).toString() + '. ' + c.name + '｜' + c.category +
      '｜自己做约' + c.cookTime + '/' + c.cookCost + '元' +
      '｜外卖约' + c.deliveryTime + '/' + c.deliveryCost + '元';
    if (c.requiredIngredients.length > 0) {
      line += '｜需要：' + c.requiredIngredients.join('、');
      line += '（家中已有 ' + c.ownedCount + '/' + c.requiredIngredients.length + ' 样）';
    }
    lines.push(line);
  });
  lines.push('');
  lines.push('请挑选最合适的 ' + RESULT_COUNT + ' 道（不足则按实际数量），按适合程度从高到低输出 JSON。');
  return lines.join('\n');
}

// ==================== 解析与校验（对齐 CloudAiService） ====================

export function extractJsonObject(text) {
  const body = text.replace(/```json/g, '').replace(/```/g, '');
  const start = body.indexOf('{');
  if (start < 0) return '';
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = start; i < body.length; i++) {
    const ch = body.charAt(i);
    if (escaped) {
      escaped = false;
      continue;
    }
    if (ch === '\\') {
      escaped = true;
      continue;
    }
    if (ch === '"') {
      inString = !inString;
      continue;
    }
    if (inString) continue;
    if (ch === '{') {
      depth++;
    } else if (ch === '}') {
      depth--;
      if (depth === 0) return body.substring(start, i + 1);
    }
  }
  return '';
}

function containsAny(text, keywords) {
  for (const k of keywords) {
    if (text.indexOf(k) >= 0) return true;
  }
  return false;
}

/** 菜名级忌口兜底校验（与 CloudAiService.dietSafe 一致） */
export function dietSafeName(name, diet) {
  if (diet.includes(0) && name.indexOf('辣') >= 0) return false;
  if (diet.includes(1) && name.indexOf('香菜') >= 0) return false;
  if (diet.includes(2) && containsAny(name, ['虾', '蟹', '鱼', '贝', '蛤', '鱿', '鲍', '海参', '海鲜'])) return false;
  if (diet.includes(3) && containsAny(name,
    ['猪', '牛', '羊', '鸡', '鸭', '鹅', '肉', '排骨', '培根', '火腿', '香肠', '虾', '蟹', '鱼', '贝', '蛤', '鱿'])) return false;
  return true;
}

/**
 * 四道闸门。返回 { items, dropped: { hallucination, dietBlocked, dup, badScore } }
 * 与 App 的差异：这里额外把"被丢弃的原因"计数，供评测统计；App 只记日志。
 */
export function validateRerank(payload, candidateNames, conditions) {
  const dropped = { hallucination: 0, dietBlocked: 0, dup: 0 };
  if (!payload || !Array.isArray(payload.items)) {
    return { items: [], dropped };
  }
  const allowed = new Set(candidateNames);
  const used = new Set();
  const result = [];

  for (const raw of payload.items) {
    const name = (raw && raw.name ? String(raw.name) : '').trim();
    if (name === '' || !allowed.has(name)) {
      dropped.hallucination++;
      continue;
    }
    if (used.has(name)) {
      dropped.dup++;
      continue;
    }
    if (!dietSafeName(name, conditions.diet)) {
      dropped.dietBlocked++;
      continue;
    }
    let score = raw.score === undefined ? 60 : Number(raw.score);
    if (!Number.isFinite(score)) score = 60;
    score = Math.max(0, Math.min(100, Math.round(score)));

    let reason = (raw.reason === undefined ? '' : String(raw.reason)).trim().replace(/\s+/g, ' ');
    if (reason.length > MAX_REASON_LEN) reason = reason.substring(0, MAX_REASON_LEN);
    if (reason === '') reason = '综合你的时间和预算，这道菜最合适';

    used.add(name);
    result.push({ name, score, reason });
  }
  result.sort((a, b) => b.score - a.score);
  return { items: result.slice(0, RESULT_COUNT), dropped };
}

// ==================== 云端调用（OpenAI 兼容，与 App 同一地址与模型） ====================

export async function callChat({ apiKey, model, systemPrompt, userPrompt, temperature = 0.3, maxTokens = 900, baseUrl = DEFAULT_BASE_URL }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 60000);
  const started = Date.now();
  try {
    const res = await fetch(baseUrl + '/chat/completions', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ' + apiKey
      },
      body: JSON.stringify({
        model: model || DEFAULT_MODEL,
        messages: [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: userPrompt }
        ],
        temperature,
        max_tokens: maxTokens
      }),
      signal: controller.signal
    });
    const latencyMs = Date.now() - started;
    const text = await res.text();
    if (!res.ok) {
      const err = new Error('HTTP ' + res.status + ' ' + text.slice(0, 200));
      err.status = res.status;
      err.latencyMs = latencyMs;
      throw err;
    }
    const json = JSON.parse(text);
    const content = json.choices && json.choices[0] && json.choices[0].message
      ? json.choices[0].message.content
      : '';
    return {
      content,
      latencyMs,
      tokens: json.usage ? json.usage.total_tokens : null
    };
  } finally {
    clearTimeout(timer);
  }
}
