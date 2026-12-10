#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S6：逐条写盘（每条写完立刻回读校验），避免一失败就全丢。"""
import io

P = 'entry/src/main/ets/service/RecommendService.ets'
n = 0


def apply_one(old, new, name):
    global n
    t = io.open(P, encoding='utf-8').read()
    if old not in t:
        raise SystemExit('未命中：' + name)
    t = t.replace(old, new, 1)
    io.open(P, 'w', encoding='utf-8', newline='\n').write(t)
    # 立刻回读，确认真的写进去了
    chk = io.open(P, encoding='utf-8').read()
    marker = new.strip().split('\n')[0].strip()
    assert marker in chk, '写入校验失败：' + name
    n += 1
    print('  ✅ ' + name)


apply_one(
    "import { ToolCallDecision } from './ToolCallGate';",
    "import { ToolCallDecision } from './ToolCallGate';\n"
    "import {\n  PreferenceSignals, PreferenceSummary, prefBonus, summarize,\n"
    "  emptySignals, MAX_PREF_BONUS\n} from './PreferenceInsight';",
    'import PreferenceInsight')

apply_one(
    """interface UserPreferenceProfile {
  favoritedDishes: string[];   // 收藏的菜名
  recentDishes: string[];      // 最近决策中出现过的菜名
  categoryCounts: number[];    // 最近决策的口味偏好计数（长度 4）
  timeCounts: number[];        // 时间偏好计数（长度 3）
  budgetCounts: number[];      // 预算偏好计数（长度 4）
}""",
    """export interface UserPreferenceProfile {
  favoritedDishes: string[];   // 收藏的菜名
  recentDishes: string[];      // 最近决策中出现过的菜名
  categoryCounts: number[];    // 最近决策的口味偏好计数（长度 4）
  timeCounts: number[];        // 时间偏好计数（长度 3）
  budgetCounts: number[];      // 预算偏好计数（长度 4）
  /** S6：有效决策样本数（"已学习 N 次"） */
  decisionCount: number;
  /** S6：D5 实测自做成本均值（0 = 没有实测数据） */
  actualCostAvg: number;
  /** S6：实测样本条数 */
  actualSamples: number;
}

/** S6：把画像压成信号层输入（纯函数层只认这一份结构） */
export function signalsOf(profile: UserPreferenceProfile | null): PreferenceSignals {
  if (profile === null) {
    return emptySignals();
  }
  return {
    decisionCount: profile.decisionCount,
    categoryCounts: profile.categoryCounts,
    timeCounts: profile.timeCounts,
    budgetCounts: profile.budgetCounts,
    favoritedDishes: profile.favoritedDishes,
    actualCostAvg: profile.actualCostAvg,
    actualSamples: profile.actualSamples
  } as PreferenceSignals;
}""",
    '扩展画像 + signalsOf')

apply_one(
    """      RecommendService.cachedProfile = {
        favoritedDishes: favoritedDishes,
        recentDishes: recentDishes,
        categoryCounts: categoryCounts,
        timeCounts: timeCounts,
        budgetCounts: budgetCounts
      };""",
    """      // S6：把 D5 的真实成本也纳入画像——它既是展示项，也是"估算 vs 实测"的活证据
      let actualCostAvg = 0;
      let actualSamples = 0;
      try {
        const actuals = await DbService.getAllDishActuals(context);
        let sum = 0;
        for (const a of actuals) {
          sum += a.cookCost;
          actualSamples += a.samples;
        }
        if (actuals.length > 0) {
          actualCostAvg = sum / actuals.length;
        }
      } catch (err) {
        Logger.warn('画像：读取实测成本失败 ' +
          (err instanceof Error ? err.message : JSON.stringify(err)));
      }
      RecommendService.cachedProfile = {
        favoritedDishes: favoritedDishes,
        recentDishes: recentDishes,
        categoryCounts: categoryCounts,
        timeCounts: timeCounts,
        budgetCounts: budgetCounts,
        decisionCount: recent.length,
        actualCostAvg: actualCostAvg,
        actualSamples: actualSamples
      };""",
    'loadProfile 纳入实测成本')

apply_one(
    """    const emptyProfile: UserPreferenceProfile = {
      favoritedDishes: [],
      recentDishes: [],
      categoryCounts: [0, 0, 0, 0],
      timeCounts: [0, 0, 0],
      budgetCounts: [0, 0, 0, 0]
    };""",
    """    const emptyProfile: UserPreferenceProfile = {
      favoritedDishes: [],
      recentDishes: [],
      categoryCounts: [0, 0, 0, 0],
      timeCounts: [0, 0, 0],
      budgetCounts: [0, 0, 0, 0],
      decisionCount: 0,
      actualCostAvg: 0,
      actualSamples: 0
    };""",
    '空画像补字段')

# 对外摘要（单独写盘）
apply_one(
    "  static async loadProfile(context: common.Context): Promise<UserPreferenceProfile> {",
    """  /**
   * S6：给界面用的画像摘要（"已学习 N 次" + 每条加权的人话解释）。
   * 读库失败返回空摘要而不是抛异常——画像不该让推荐页白屏。
   */
  static async getPreferenceSummary(context: common.Context): Promise<PreferenceSummary> {
    try {
      const profile = await RecommendService.loadProfile(context);
      return summarize(signalsOf(profile), CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS);
    } catch (err) {
      Logger.warn('getPreferenceSummary 失败 ' +
        (err instanceof Error ? err.message : JSON.stringify(err)));
      return summarize(emptySignals(), CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS);
    }
  }

  static async loadProfile(context: common.Context): Promise<UserPreferenceProfile> {""",
    'getPreferenceSummary')

print('共 %d 处（每条已回读校验）' % n)
