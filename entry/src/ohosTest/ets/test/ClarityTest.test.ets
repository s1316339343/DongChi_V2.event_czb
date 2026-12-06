import { describe, it, expect } from '@ohos/hypium';
import { ConstraintService, ClarifyPayload, ConflictAnalysis } from '../../../main/ets/service/ConstraintService';
import { RecommendConditions, LocalDish } from '../../../main/ets/service/DishTypes';
import { LOCAL_DISHES } from '../../../main/ets/service/LocalDishes';

/**
 * ClarityTest — C1/C2/C3 的确定性测试
 *
 * 覆盖三件事，全部不依赖网络：
 *   C1 冲突检测：什么条件下触发、什么条件下不触发
 *   C2 紧度归因：预算放宽会多出候选；**时间放宽候选不变**（这是代码结构决定的事实）
 *   C3 澄清闸门：问题句长度、选项必须在允许集合内、不许重复
 *
 * 为什么"时间放宽候选不变"必须有一条断言：
 * 它是澄清 UI 不提供"延长时间"选项的依据。若哪天有人把时间改成硬过滤，
 * 这条用例会失败，从而强制他重新考虑 UI 的选项列表。
 */

function makeConditions(diet: number[], budget: number, time: number): RecommendConditions {
  const labels: string[] = [];
  for (const i of diet) {
    labels.push(['不吃辣', '不吃香菜', '不吃海鲜', '素食'][i]);
  }
  return {
    category: 0,
    categoryName: '家常清淡',
    time: time,
    timeLabel: '30分钟',
    budget: budget,
    budgetLabel: budget >= 0 ? (budget + '档') : '不限',
    diet: diet,
    dietLabels: labels,
    ingredients: [],
    hasNoIngredients: true
  } as RecommendConditions;
}

/** 找 3 道"必须买 2 样以上"的菜（用户只登记了 1 样食材） */
function findShoppingHeavyDishes(only: string): LocalDish[] {
  const picked: LocalDish[] = [];
  for (const dish of LOCAL_DISHES) {
    const req: string[] = dish.requiredIngredients || [];
    if (req.length < 2) continue;
    let missing = 0;
    for (const r of req) {
      if (r !== only) missing++;
    }
    if (missing >= 2) {
      picked.push(dish);
    }
    if (picked.length >= 3) break;
  }
  return picked;
}

export default function clarityTest() {
  describe('C1 冲突检测', () => {
    it('条件宽松且候选充足时不应触发', 0, () => {
      const conditions = makeConditions([], 3, 1);
      const analysis: ConflictAnalysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      expect(analysis.triggered).assertFalse();
      expect(analysis.poolSize > 100).assertTrue();
    });

    it('前 3 道菜都要再买 2 样以上时应触发', 0, () => {
      const conditions = makeConditions([], 3, 1);
      conditions.hasNoIngredients = false;
      conditions.ingredients = ['鸡蛋'];
      const focus = findShoppingHeavyDishes('鸡蛋');
      expect(focus.length).assertEqual(3);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions, focus);
      expect(analysis.triggered).assertTrue();
      expect(analysis.reason.length > 0).assertTrue();
    });
  });

  describe('C2 紧度归因', () => {
    it('预算放宽应当增加候选，并生成一个预算选项', 0, () => {
      const conditions = makeConditions([], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      let budgetEvidence = -1;
      let i = 0;
      for (const e of analysis.evidence) {
        if (e.key === 'budget') budgetEvidence = i;
        i++;
      }
      expect(budgetEvidence >= 0).assertTrue();
      expect(analysis.evidence[budgetEvidence].gain > 0).assertTrue();
      expect(analysis.options.length > 0).assertTrue();
      expect(analysis.options[0].key).assertEqual('budget');
    });

    it('时间放宽不会增加任何候选（时间不是硬过滤）', 0, () => {
      const conditions = makeConditions([], 0, 0);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      let found = false;
      for (const e of analysis.evidence) {
        if (e.key === 'time') {
          found = true;
          expect(e.gain).assertEqual(0);
        }
      }
      expect(found).assertTrue();
      // 因此选项里不应出现 time
      for (const opt of analysis.options) {
        expect(opt.key === 'budget').assertTrue();
      }
    });

    it('忌口永远不作为可放宽项', 0, () => {
      const conditions = makeConditions([0, 1, 2, 3], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      for (const opt of analysis.options) {
        const key: string = opt.key as string;
        expect(key === 'budget' || key === 'time').assertTrue();
      }
    });
  });

  describe('C3 澄清闸门', () => {
    it('合法载荷应通过', 0, () => {
      const conditions = makeConditions([], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      const ids: string[] = [analysis.options[0].id];
      const payload: ClarifyPayload = { question: '要不要把预算放宽一档试试？', optionIds: ids };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertTrue();
      expect(result.options.length).assertEqual(1);
      expect(result.failReason).assertEqual('');
    });

    it('问题句过长应被拒绝并给出兜底', 0, () => {
      const conditions = makeConditions([], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      let long = '';
      for (let i = 0; i < 80; i++) long += '很';
      const payload: ClarifyPayload = { question: long, optionIds: [analysis.options[0].id] };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertFalse();
      expect(result.failReason.length > 0).assertTrue();
      expect(result.question.length > 0).assertTrue();
    });

    it('编造的选项应被拒绝', 0, () => {
      const conditions = makeConditions([], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      const payload: ClarifyPayload = { question: '要不要放宽条件？', optionIds: ['diet-remove-all'] };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertFalse();
      expect(result.failReason.indexOf('不在允许集合') >= 0).assertTrue();
    });

    it('重复选项应被拒绝', 0, () => {
      const conditions = makeConditions([], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      const id: string = analysis.options[0].id;
      const payload: ClarifyPayload = { question: '要不要放宽预算试试？', optionIds: [id, id] };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertFalse();
      expect(result.failReason.indexOf('重复') >= 0).assertTrue();
    });
  });

  describe('选项应用', () => {
    it('应用预算选项只改预算，不动其他字段', 0, () => {
      const conditions = makeConditions([0], 0, 1);
      const analysis = ConstraintService.analyze(LOCAL_DISHES, conditions);
      const applied = ConstraintService.applyOption(conditions, analysis.options[0]);
      expect(applied.budget).assertEqual(1);
      expect(applied.time).assertEqual(1);
      expect(applied.diet.length).assertEqual(1);
    });
  });
}
