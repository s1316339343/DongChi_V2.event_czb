/**
 * engine.mjs — 决策链路的纯逻辑（浏览器与 Node 共用）
 *
 * 为什么单独抽出来
 * ----------------
 * 这份代码要被三种环境用：① App（ArkTS，逐行对应）；② Node 评测脚本；③ Web 复现台。
 * 如果网页端再抄一遍，仓库里就会出现三份规则，改动必然漂移——本项目已经为此吃过一次亏。
 * 所以这里只放**不依赖任何 Node API** 的纯函数：输入菜品数组与条件，输出候选、排序、校验结果。
 * 文件读写全部放在 kitchen.mjs（Node 专用）；网络调用用 fetch（浏览器与 Node 20+ 都支持）。
 *
 * 与 App 的对应关系（评审可直接核对）
 * ----------------------------------
 *   isDietSafe / isBudgetSafe / legalPool  ↔ RecommendService.retrieveCandidates 的硬约束段
 *   scoreDishes                            ↔ 同上（权重与三个优先级分支）
 *   pickLocalTop3                          ↔ RecommendService.pickAndExplain（offset 固定 0）
 *   buildCandidates                        ↔ RecommendService.toCandidateList（含同形态配额）
 *   formOf                                 ↔ RecommendService.formOf
 *   buildSystemPrompt                      ↔ CloudAiService.buildSystemPrompt
 *   buildRerankPrompt                      ↔ CloudAiService.buildRerankPrompt
 *   extractJsonObject                      ↔ CloudAiService.extractJsonObject
 *   validateRerank / dietSafeName          ↔ CloudAiService.validateRerank / dietSafe
 */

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
 * 不会被误判成"包"这一类）。用于候选窗口的同形态配额与多样性指标。
 */
const FORM_SUFFIXES = ['沙拉', '汤', '粥', '面', '饭', '饼', '饺', '包', '粉', '锅', '卷', '串'];
export const FORM_QUOTA = 2;

export function formOf(name) {
  for (const suffix of FORM_SUFFIXES) {
    if (name.endsWith(suffix)) return suffix;
  }
  return '其他';
}

// ==================== 硬约束 ====================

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

/** 通过全部硬约束的菜（顺序按 分类 → 菜名） */
export function legalPool(dishes, conditions) {
  return dishes
    .filter(d => isDietSafe(d, conditions.diet) && isBudgetSafe(d, conditions.budget))
    .sort((a, b) => (a.category - b.category) || a.name.localeCompare(b.name, 'zh'));
}

/** 标注工作纸用的呈现收窄：同分类 + 不慢于要求 */
export function referencePool(dishes, conditions) {
  return legalPool(dishes, conditions).filter(d => {
    if (d.category !== conditions.category) return false;
    if (conditions.time >= 0 && d.timeRank > conditions.time) return false;
    return true;
  });
}

// ==================== 本地打分 ====================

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

      return { dish, score, matchRate };
    });

  // 同分并列必须显式 tie-break：实测最高分并列中位数 23 道、最多 131 道。
  // 分数降序 → 食材匹配度降序 → 其余保持原顺序（保留菜品库人工排列的常见度优先级）。
  // 【失败记录】曾试过"同分取更便宜的"，命中率从 0.133 掉到 0.042 —— 便宜不是"想吃"的好代理。
  scored.sort((a, b) => {
    if (b.score !== a.score) return b.score - a.score;
    return b.matchRate - a.matchRate;
  });
  return scored;
}

/** 本地推荐（对应 pickAndExplain，offset 固定 0） */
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

// ---- 本地模板理由（逐字对齐 RecommendService.pickAndExplain 的文案）----
// A7′ 需要把两个方案的"理由"放在同一把尺子上比，所以这里必须忠实复刻 App 的模板文案，
// 不能用"更好听的文案"代替——那样比出来的不是 App 的真实表现。
const NO_INGREDIENT_REASONS = [
  '家里暂时没食材也没关系！这道菜只需基础调料就能做，快去采购吧',
  '无需特殊食材，基础调味料就能搞定，非常适合现买现做',
  '这道菜对食材要求低，简单买几样就能做出美味一餐'
];
const FALLBACK_REASONS = [
  '这道菜非常适合你今天的条件，快试试吧！',
  '简单易做又美味，强烈推荐！',
  '营养美味，轻松搞定一餐'
];

/** 对应 hasRequiredIngredients：满足 60% 核心食材即算齐备 */
export function hasRequiredIngredients(required, userIngredients) {
  if (userIngredients.length === 0) return false;
  if (required.length === 0) return true;
  let match = 0;
  for (const req of required) {
    if (userIngredients.indexOf(req) >= 0) match++;
  }
  const threshold = Math.max(1, Math.ceil(required.length * 0.6));
  return match >= threshold;
}

/** 本地推荐的完整返回（含理由）：对应 pickAndExplain 的挑选 + 理由生成 */
export function localPicks(scored, conditions) {
  const dishes = scored.length === 0 ? [] : (() => {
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
    return selected.slice(0, RESULT_COUNT);
  })();

  return dishes.map((dish, index) => {
    const required = dish.requiredIngredients || [];
    let reason = dish.reason || '';
    if (conditions.hasNoIngredients) {
      reason = NO_INGREDIENT_REASONS[index % NO_INGREDIENT_REASONS.length];
    } else if (conditions.ingredients.length > 0) {
      const matchRate = ingredientMatchRate(required, conditions.ingredients);
      const missing = required.filter(r => conditions.ingredients.indexOf(r) < 0);
      if (matchRate >= 0.8) {
        reason = missing.length > 0
          ? '你家里已有大部分食材，只需补买' + missing.join('、') + '就能做！'
          : '所需食材家里全都有，直接开做！';
      } else if (matchRate >= 0.4) {
        reason = '家里有部分食材，再买' + missing.join('、') + '就能复刻这道美味';
      } else if (!reason) {
        reason = FALLBACK_REASONS[index % FALLBACK_REASONS.length];
      }
    }
    return {
      name: dish.name,
      reason: reason,
      hasIngredients: !conditions.hasNoIngredients &&
        hasRequiredIngredients(required, conditions.ingredients)
    };
  });
}

/** 送给模型的 12 个候选（含同形态配额） */
export function buildCandidates(scored, conditions) {
  const limit = Math.min(scored.length, MAX_RERANK_CANDIDATES);
  const picked = [];
  const used = new Set();
  const perForm = new Map();

  for (const item of scored) {
    if (picked.length >= limit) break;
    if (used.has(item.dish.name)) continue;
    const form = formOf(item.dish.name);
    const cur = perForm.get(form) || 0;
    if (form !== '其他' && cur >= FORM_QUOTA) continue;
    perForm.set(form, cur + 1);
    used.add(item.dish.name);
    picked.push(item);
  }

  return picked.map(({ dish, score }) => {
    let owned = 0;
    if (!conditions.hasNoIngredients) {
      for (const req of dish.requiredIngredients) {
        if (conditions.ingredients.indexOf(req) >= 0) owned++;
      }
    }
    return {
      name: dish.name,
      category: CATEGORY_NAMES[dish.category] || '',
      cookTime: dish.cookTime,
      cookCost: dish.cookCost,
      deliveryTime: dish.deliveryTime,
      deliveryCost: dish.deliveryCost,
      requiredIngredients: dish.requiredIngredients,
      ownedCount: owned,
      localScore: score
    };
  });
}

// ==================== 提示词 ====================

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

// ==================== 解析与四道闸门 ====================

export function extractJsonObject(text) {
  const body = String(text).replace(/```json/g, '').replace(/```/g, '');
  const start = body.indexOf('{');
  if (start < 0) return '';
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = start; i < body.length; i++) {
    const ch = body.charAt(i);
    if (escaped) { escaped = false; continue; }
    if (ch === '\\') { escaped = true; continue; }
    if (ch === '"') { inString = !inString; continue; }
    if (inString) continue;
    if (ch === '{') depth++;
    else if (ch === '}') {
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

/** 菜名级忌口兜底校验 */
export function dietSafeName(name, diet) {
  if (diet.includes(0) && name.indexOf('辣') >= 0) return false;
  if (diet.includes(1) && name.indexOf('香菜') >= 0) return false;
  if (diet.includes(2) && containsAny(name, ['虾', '蟹', '鱼', '贝', '蛤', '鱿', '鲍', '海参', '海鲜'])) return false;
  if (diet.includes(3) && containsAny(name,
    ['猪', '牛', '羊', '鸡', '鸭', '鹅', '肉', '排骨', '培根', '火腿', '香肠', '虾', '蟹', '鱼', '贝', '蛤', '鱿'])) return false;
  return true;
}

/**
 * 四道闸门。返回 { items, dropped, logs }
 * logs 是逐条判定轨迹（给复现台展示用，App 里对应 Logger.warn）。
 */
export function validateRerank(payload, candidateNames, conditions) {
  const dropped = { hallucination: 0, dietBlocked: 0, dup: 0 };
  const logs = [];
  if (!payload || !Array.isArray(payload.items)) {
    return { items: [], dropped, logs };
  }
  const allowed = new Set(candidateNames);
  const used = new Set();
  const result = [];

  for (const raw of payload.items) {
    const name = (raw && raw.name ? String(raw.name) : '').trim();
    if (name === '' || !allowed.has(name)) {
      dropped.hallucination++;
      logs.push({ name, verdict: 'drop', gate: '白名单', detail: '不在候选清单内（疑似幻觉）' });
      continue;
    }
    if (used.has(name)) {
      dropped.dup++;
      logs.push({ name, verdict: 'drop', gate: '去重', detail: '重复菜名' });
      continue;
    }
    if (!dietSafeName(name, conditions.diet)) {
      dropped.dietBlocked++;
      logs.push({ name, verdict: 'drop', gate: '二次忌口', detail: '菜名命中忌口关键词' });
      continue;
    }
    let score = raw.score === undefined ? 60 : Number(raw.score);
    if (!Number.isFinite(score)) score = 60;
    const rawScore = score;
    score = Math.max(0, Math.min(100, Math.round(score)));
    const scoreNote = rawScore === score ? '合法' : `越界（${rawScore} → ${score}）`;

    let reason = (raw.reason === undefined ? '' : String(raw.reason)).trim().replace(/\s+/g, ' ');
    let reasonNote = '长度 ' + reason.length;
    if (reason.length > MAX_REASON_LEN) {
      reason = reason.substring(0, MAX_REASON_LEN);
      reasonNote += ' → 截断至 ' + MAX_REASON_LEN;
    }
    if (reason === '') {
      reason = '综合你的时间和预算，这道菜最合适';
      reasonNote = '为空 → 兜底句';
    }

    used.add(name);
    logs.push({ name, verdict: 'keep', gate: '白名单✓ 二次忌口✓ 分数夹取✓ 文本约束✓', detail: `分数${scoreNote}；理由${reasonNote}` });
    result.push({ name, score, reason });
  }
  result.sort((a, b) => b.score - a.score);
  return { items: result.slice(0, RESULT_COUNT), dropped, logs };
}

// ==================== 云端调用 ====================

export async function callChat({ apiKey, model, systemPrompt, userPrompt, temperature = 0.3, maxTokens = 900, baseUrl = DEFAULT_BASE_URL, timeoutMs = 60000 }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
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
    return { content, latencyMs, tokens: json.usage ? json.usage.total_tokens : null };
  } finally {
    clearTimeout(timer);
  }
}
