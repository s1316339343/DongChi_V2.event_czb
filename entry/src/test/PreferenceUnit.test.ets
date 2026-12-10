import { describe, it, expect } from '@ohos/hypium';
import {
  prefBonus, implicitBonus, summarize, emptySignals,
  PreferenceSignals, PreferenceSummary, MAX_PREF_BONUS, MIN_PREF_COUNT
} from '../main/ets/service/PreferenceInsight';

/**
 * PreferenceUnit — 偏好画像的纯逻辑测试（S6）
 *
 * 为什么这组要钉死上限与门槛：
 * 偏好是**推测出来的**加权，而忌口/预算是用户**明说**的硬约束。
 * 一旦偏好加成能翻掉硬约束，个性化就变成了"教用户破戒"。
 * 所以这里最重要的是三条：
 *   · 隐式统计封顶 MAX_PREF_BONUS（10 分），远小于一次硬约束匹配（40 分）；
 *   · 同类出现少于 MIN_PREF_COUNT（2 次）不加权；
 *   · 收藏是显式动作，单独 +8，但同样不能让空画像凭空加分。
 */

function signals(over: Partial<PreferenceSignals>): PreferenceSignals {
  const base = emptySignals();
  return {
    decisionCount: over.decisionCount === undefined ? base.decisionCount : over.decisionCount,
    categoryCounts: over.categoryCounts === undefined ? base.categoryCounts : over.categoryCounts,
    timeCounts: over.timeCounts === undefined ? base.timeCounts : over.timeCounts,
    budgetCounts: over.budgetCounts === undefined ? base.budgetCounts : over.budgetCounts,
    favoritedDishes: over.favoritedDishes === undefined ? base.favoritedDishes : over.favoritedDishes,
    actualCostAvg: over.actualCostAvg === undefined ? 0 : over.actualCostAvg,
    actualSamples: over.actualSamples === undefined ? 0 : over.actualSamples
  } as PreferenceSignals;
}

const CATS: string[] = ['家常清淡', '重口过瘾', '健康轻食', '快餐速食'];
const TIMES: string[] = ['10分钟搞定', '30分钟', '1小时以上'];
const BUDGETS: string[] = ['10元以内', '20元以内', '50元以内', '不设限'];

export default function preferenceUnitTest() {
  describe('PreferenceInsight', () => {

    it('空画像不加分', 0, () => {
      const s = signals({});
      expect(prefBonus(s, 0, 0, 0, '番茄炒蛋')).assertEqual(0);
    });

    it('同类只出现1次不加权（门槛）', 0, () => {
      const s = signals({ decisionCount: 1, categoryCounts: [1, 0, 0, 0] });
      expect(prefBonus(s, 0, 0, 0, '番茄炒蛋')).assertEqual(0);
    });

    it('口味命中达到门槛 +4', 0, () => {
      const s = signals({ decisionCount: 4, categoryCounts: [3, 1, 0, 0] });
      expect(implicitBonus(s, 0, 2, 3)).assertEqual(4);
    });

    it('口味不命中不加分', 0, () => {
      const s = signals({ decisionCount: 4, categoryCounts: [3, 1, 0, 0] });
      expect(implicitBonus(s, 1, 2, 3)).assertEqual(0);
    });

    it('时间+预算命中各 +3（合计与口味叠加）', 0, () => {
      const s = signals({
        decisionCount: 5,
        categoryCounts: [3, 0, 0, 0],
        timeCounts: [0, 4, 0],
        budgetCounts: [0, 0, 4, 0]
      });
      // 口味 4 + 时间 3 + 预算 3 = 10（正好等于上限）
      expect(implicitBonus(s, 0, 1, 2)).assertEqual(MAX_PREF_BONUS);
    });

    it('隐式加成封顶为 MAX_PREF_BONUS', 0, () => {
      const s = signals({
        decisionCount: 9,
        categoryCounts: [9, 0, 0, 0],
        timeCounts: [0, 0, 9],
        budgetCounts: [0, 0, 0, 9]
      });
      const v = implicitBonus(s, 0, 2, 3);
      expect(v <= MAX_PREF_BONUS).assertTrue();
      expect(v).assertEqual(MAX_PREF_BONUS);
    });

    it('收藏单独 +8（不计入隐式上限）', 0, () => {
      const s = signals({ decisionCount: 0, favoritedDishes: ['番茄炒蛋'] });
      expect(prefBonus(s, 0, 0, 0, '番茄炒蛋')).assertEqual(8);
    });

    it('收藏且隐式命中时两者相加', 0, () => {
      const s = signals({
        decisionCount: 4,
        categoryCounts: [3, 0, 0, 0],
        favoritedDishes: ['番茄炒蛋']
      });
      // 隐式 4 + 收藏 8 = 12
      expect(prefBonus(s, 0, 2, 3, '番茄炒蛋')).assertEqual(12);
    });

    it('门槛常量与上限常量符合文档口径', 0, () => {
      expect(MIN_PREF_COUNT).assertEqual(2);
      expect(MAX_PREF_BONUS).assertEqual(10);
    });

    it('摘要在样本不足时说明"暂时按通用规则"', 0, () => {
      const s = signals({ decisionCount: 1, categoryCounts: [1, 0, 0, 0] });
      const sum: PreferenceSummary = summarize(s, CATS, TIMES, BUDGETS);
      expect(sum.hasSignal).assertFalse();
      expect(sum.learned).assertEqual(1);
      expect(sum.lines.length > 0).assertTrue();
      expect(sum.lines[sum.lines.length - 1].indexOf('暂时按通用规则') >= 0).assertTrue();
    });

    it('摘要逐条给出可解释的加权理由', 0, () => {
      const s = signals({
        decisionCount: 6,
        categoryCounts: [4, 1, 1, 0],
        timeCounts: [0, 5, 1],
        budgetCounts: [1, 0, 5, 0],
        favoritedDishes: ['番茄炒蛋', '鸡蛋羹']
      });
      const sum: PreferenceSummary = summarize(s, CATS, TIMES, BUDGETS);
      expect(sum.hasSignal).assertTrue();
      expect(sum.lines.length).assertEqual(4);
      expect(sum.lines[0].indexOf('家常清淡') >= 0).assertTrue();
      expect(sum.lines[3].indexOf('收藏过 2 道菜') >= 0).assertTrue();
    });

    it('有实测成本时摘要带出金额，无实测时为空串', 0, () => {
      const withCost = summarize(
        signals({ actualCostAvg: 17.5, actualSamples: 16 }), CATS, TIMES, BUDGETS);
      expect(withCost.costText.indexOf('17.5') >= 0).assertTrue();
      expect(withCost.costText.indexOf('16 条') >= 0).assertTrue();

      const noCost = summarize(signals({}), CATS, TIMES, BUDGETS);
      expect(noCost.costText).assertEqual('');
    });
  });
}
