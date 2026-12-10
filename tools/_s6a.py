#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S6 第 2 步：画像接入实测成本 + 打分改用 prefBonus + 对外提供 insight。"""
import io

n = 0


def patch(path, pairs):
    global n
    t = io.open(path, encoding='utf-8').read()
    for old, new, name in pairs:
        if old not in t:
            raise SystemExit('未命中 %s :: %s' % (path, name))
        t = t.replace(old, new, 1)
        n += 1
        print('  %s : %s' % (path.split('/')[-1], name))
    io.open(path, 'w', encoding='utf-8', newline='\n').write(t)


RS = 'entry/src/main/ets/service/RecommendService.ets'

# 1) import + 画像扩展字段
patch(RS, [
    ("import { ToolCallDecision } from './ToolCallGate';",
     "import { ToolCallDecision } from './ToolCallGate';\n"
     "import {\n  PreferenceSignals, PreferenceSummary, prefBonus, summarize,\n  emptySignals, MAX_PREF_BONUS\n} from './PreferenceInsight';",
     'import PreferenceInsight'),

    ("""// ========== 用户偏好画像（P1：个性化反馈闭环）==========
// 从收藏 + 最近决策记录聚合而来，用于注入 AI prompt 与本地推荐打分
interface UserPreferenceProfile {
  favoritedDishes: string[];   // 收藏的菜名
  recentDishes: string[];      // 最近决策中出现过的菜名
  categoryCounts: number[];    // 最近决策的口味偏好计数（长度 4）
  timeCounts: number[];        // 时间偏好计数（长度 3）
  budgetCounts: number[];      // 预算偏好计数（长度 4）
}""",
     """// ========== 用户偏好画像（P1 起点，S6 扩展）==========
// 从收藏 + 最近决策记录 + D5 实测成本聚合而来，用于注入 AI prompt 与本地推荐打分
export interface UserPreferenceProfile {
  favoritedDishes: string[];   // 收藏的菜名
  recentDishes: string[];      // 最近决策中出现过的菜名
  categoryCounts: number[];    // 最近决策的口味偏好计数（长度 4）
  timeCounts: number[];        // 时间偏好计数（长度 3）
  budgetCounts: number[];      // 预算偏好计数（长度 4）
  /** S6：有效决策样本数（画像的"已学习 N 次"） */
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
     '扩展 UserPreferenceProfile + signalsOf'),

    # 2) loadProfile：填入新字段（含实测成本）
    ("""      RecommendService.cachedProfile = {
        favoritedDishes: favoritedDishes,
        recentDishes: recentDishes,
        categoryCounts: categoryCounts,
        timeCounts: timeCounts,
        budgetCounts: budgetCounts
      };""",
     """      // S6：把 D5 的真实成本也纳入画像——它既是展示项，也是"估算值 vs 实测"的活证据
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
     'loadProfile 纳入实测成本'),

    ("""    const emptyProfile: UserPreferenceProfile = {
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
     '空画像补字段'),

    # 3) 打分：收藏 +15 改为 prefBonus（隐式 ≤10 + 收藏 8）
    ("""        if (profile !== null && profile.favoritedDishes.indexOf(dish.name) >= 0) {
          score += 15;
        }""",
     """        // S6：偏好加成走纯函数（隐式统计 ≤10 分，收藏单独 +8 且不计入上限）。
        // 上限在这里是硬保证：偏好永远翻不掉忌口/预算这类硬约束结论。
        if (profile !== null) {
          score += prefBonus(signalsOf(profile), dish.category, dish.timeRank,
            dish.budgetRank, dish.name);
        }""",
     '打分改用 prefBonus'),
])

# 4) 对外暴露 insight
t = io.open(RS, encoding='utf-8').read()
if 'static async getPreferenceSummary' not in t:
    anchor = "  static async loadProfile(context: common.Context): Promise<UserPreferenceProfile> {"
    add = """  /**
   * S6：给界面用的画像摘要（"已学习 N 次 + 每一条加权的人话解释"）。
   * 读库失败时返回空摘要而不是抛异常——画像不该让推荐页白屏。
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

"""
    t = t.replace(anchor, add + anchor, 1)
    io.open(RS, 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  RecommendService.ets : getPreferenceSummary')

print('共 %d 处' % n)
