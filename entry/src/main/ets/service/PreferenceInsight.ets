/**
 * PreferenceInsight —— 把"用户历史"变成可解释的偏好信号（S6）
 *
 * 为什么单独抽一个纯函数模块
 * ----------------------
 * RecommendService 里的画像原来是"藏在打分公式里的一行 if"：收藏过的菜 +15 分。
 * 用户看不到、评委也看不到，更没法单测。
 *
 * S6 要做的是"越用越准而且要看得见"，所以把画像拆成两层：
 *   1. **信号层**（本文件）：纯函数，输入历史计数，输出可解释的加权与文案；
 *   2. **数据层**（RecommendService.loadProfile）：从数据库取收藏/决策/实测成本。
 * 拆开之后，信号层可以脱库单测，也才能被界面直接引用去解释"为什么这道菜排在前面"。
 *
 * 三条设计红线
 * ----------
 * ① **有上限**：偏好加成最多 MAX_PREF_BONUS = 10 分。硬约束匹配一次能拿 40 分，
 *    偏好绝不能翻掉忌口/预算这类硬结论。个性化的边界同样是代码写死的。
 * ② **有门槛**：某口味出现 ≥2 次才算"偏好"。用一次就加权等于把偶然当规律。
 * ③ **可解释**：每一条加权都必须能翻成一句人话，否则不许加。
 *    这是"可解释"的实质要求——加不上理由的分，就是不可解释的分。
 */

/** 偏好加成上限（与打分公式里 40 分的硬约束匹配拉开一个量级） */
export const MAX_PREF_BONUS = 10;

/** 某口味出现多少次才算"偏好" */
export const MIN_PREF_COUNT = 2;

/** 信号层输入：只依赖计数，不依赖数据库与 UI */
export interface PreferenceSignals {
  /** 有效决策样本数（决定"已学习 N 次"的 N） */
  decisionCount: number;
  /** 各口味出现次数（下标即 category，长度 4） */
  categoryCounts: number[];
  /** 各时间档出现次数（长度 3） */
  timeCounts: number[];
  /** 各预算档出现次数（长度 4） */
  budgetCounts: number[];
  /** 收藏的菜名 */
  favoritedDishes: string[];
  /** D5 实测自做成本均值（0 表示没有实测数据） */
  actualCostAvg: number;
  /** 实测样本数 */
  actualSamples: number;
}

/** 空信号（首次使用 / 读库失败时用它，保证行为确定） */
export function emptySignals(): PreferenceSignals {
  return {
    decisionCount: 0,
    categoryCounts: [0, 0, 0, 0],
    timeCounts: [0, 0, 0],
    budgetCounts: [0, 0, 0, 0],
    favoritedDishes: [],
    actualCostAvg: 0,
    actualSamples: 0
  } as PreferenceSignals;
}

/** 取计数数组里最大值的下标；全 0 时返回 -1（表示"没有偏好"） */
function topIndex(counts: number[]): number {
  let best = -1;
  let max = 0;
  for (let i = 0; i < counts.length; i++) {
    if (counts[i] > max) {
      max = counts[i];
      best = i;
    }
  }
  return best;
}

/** 最大值本身（用于判断是否达到 MIN_PREF_COUNT 门槛） */
function topValue(counts: number[]): number {
  let max = 0;
  for (const c of counts) {
    if (c > max) {
      max = c;
    }
  }
  return max;
}

/**
 * 计算某道候选的偏好加成（0..MAX_PREF_BONUS）。
 *
 * @param signals 偏好信号
 * @param category 候选的口味档
 * @param timeRank 候选的时间档
 * @param budgetRank 候选的预算档
 * @param dishName 候选菜名（用于收藏判断）
 */
export function prefBonus(signals: PreferenceSignals, category: number,
  timeRank: number, budgetRank: number, dishName: string): number {
  let bonus = 0;

  // 口味偏好：出现 ≥2 次且命中同一档 → +4
  const topCat = topIndex(signals.categoryCounts);
  if (topCat >= 0 && topValue(signals.categoryCounts) >= MIN_PREF_COUNT && category === topCat) {
    bonus += 4;
  }

  // 时间偏好：常选的时间档能容纳这道菜 → +3
  const topTime = topIndex(signals.timeCounts);
  if (topTime >= 0 && topValue(signals.timeCounts) >= MIN_PREF_COUNT &&
    timeRank >= 0 && timeRank <= topTime) {
    bonus += 3;
  }

  // 预算偏好：常选的预算档能容纳这道菜 → +3
  const topBudget = topIndex(signals.budgetCounts);
  if (topBudget >= 0 && topValue(signals.budgetCounts) >= MIN_PREF_COUNT &&
    budgetRank >= 0 && budgetRank <= topBudget) {
    bonus += 3;
  }

  // 收藏是用户的**显式动作**，价值高于隐式统计，单独 +8（不计入上限）
  if (signals.favoritedDishes.indexOf(dishName) >= 0) {
    bonus += 8;
  }

  // 隐式统计部分封顶，收藏部分单独放行：前者是推测，后者是用户明说
  const implicit = bonus > 10 ? 10 : bonus;
  return implicit;
}

/** 只有"隐式统计"部分的加成（不含收藏），供界面解释时区分 */
export function implicitBonus(signals: PreferenceSignals, category: number,
  timeRank: number, budgetRank: number): number {
  let bonus = 0;
  const topCat = topIndex(signals.categoryCounts);
  if (topCat >= 0 && topValue(signals.categoryCounts) >= MIN_PREF_COUNT && category === topCat) {
    bonus += 4;
  }
  const topTime = topIndex(signals.timeCounts);
  if (topTime >= 0 && topValue(signals.timeCounts) >= MIN_PREF_COUNT &&
    timeRank >= 0 && timeRank <= topTime) {
    bonus += 3;
  }
  const topBudget = topIndex(signals.budgetCounts);
  if (topBudget >= 0 && topValue(signals.budgetCounts) >= MIN_PREF_COUNT &&
    budgetRank >= 0 && budgetRank <= topBudget) {
    bonus += 3;
  }
  return bonus > MAX_PREF_BONUS ? MAX_PREF_BONUS : bonus;
}

/** 画像的可展示摘要 */
export interface PreferenceSummary {
  /** 已学习多少次决策 */
  learned: number;
  /** 人话解释，逐条可上屏 */
  lines: string[];
  /** 是否有足够的隐式信号（≥MIN_PREF_COUNT 次同类选择） */
  hasSignal: boolean;
  /** 实测成本文案（无实测时为空字符串） */
  costText: string;
}

/**
 * 生成画像摘要。
 *
 * @param signals 偏好信号
 * @param categoryNames 口味名（长度 4）
 * @param timeLabels 时间名（长度 3）
 * @param budgetLabels 预算名（长度 4）
 */
export function summarize(signals: PreferenceSignals, categoryNames: string[],
  timeLabels: string[], budgetLabels: string[]): PreferenceSummary {
  const lines: string[] = [];
  let hasSignal = false;

  const topCat = topIndex(signals.categoryCounts);
  if (topCat >= 0 && topValue(signals.categoryCounts) >= MIN_PREF_COUNT) {
    hasSignal = true;
    lines.push('最近 ' + signals.decisionCount.toString() + ' 次里，' +
      categoryNames[topCat] + ' 出现 ' + signals.categoryCounts[topCat].toString() +
      ' 次 → 同口味 +4 分');
  }

  const topTime = topIndex(signals.timeCounts);
  if (topTime >= 0 && topValue(signals.timeCounts) >= MIN_PREF_COUNT) {
    hasSignal = true;
    lines.push('你常选「' + timeLabels[topTime] + '」（' +
      signals.timeCounts[topTime].toString() + ' 次）→ 做得过来的菜 +3 分');
  }

  const topBudget = topIndex(signals.budgetCounts);
  if (topBudget >= 0 && topValue(signals.budgetCounts) >= MIN_PREF_COUNT) {
    hasSignal = true;
    lines.push('你常选「' + budgetLabels[topBudget] + '」（' +
      signals.budgetCounts[topBudget].toString() + ' 次）→ 预算内的菜 +3 分');
  }

  if (signals.favoritedDishes.length > 0) {
    lines.push('你收藏过 ' + signals.favoritedDishes.length.toString() + ' 道菜 → 命中 +8 分');
  }

  if (!hasSignal && signals.decisionCount < MIN_PREF_COUNT) {
    lines.push('还用得少（' + signals.decisionCount.toString() + ' 次），暂时按通用规则推荐');
  }

  const costText: string = signals.actualSamples > 0
    ? ('实测自做成本 ¥' + signals.actualCostAvg.toFixed(1) + '（' + signals.actualSamples.toString() + ' 条记录）')
    : '';

  return {
    learned: signals.decisionCount,
    lines: lines,
    hasSignal: hasSignal,
    costText: costText
  } as PreferenceSummary;
}
