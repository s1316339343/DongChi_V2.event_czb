import { describe, it, expect } from '@ohos/hypium';
import { RecommendService } from '../main/ets/service/RecommendService';
import { AiDish } from '../main/ets/service/DishTypes';
import { ConflictAnalysis } from '../main/ets/service/ConstraintService';

/**
 * RecommendUnit — 推荐管道的性质测试（本地跑，不需要设备）
 *
 * 这里不做"某道菜必须排第一"这种脆断言（菜品库一改就红，而且它测的是数据不是逻辑），
 * 只测**应当永远成立的性质**：
 *   1. 返回 3 道，且不重复
 *   2. 同输入两次结果一致（确定性 —— 一次运行的结论才可复现）
 *   3. 预算越宽松，合规池越大（单调性）
 *   4. 忌口越多，合规池越小（单调性）
 *   5. 不触发冲突时，给出的选项必须为空（不能凭空给按钮）
 */
export default function recommendUnit() {
  describe('本地推荐管道', () => {
    it('应返回 3 道菜且不重复', 0, () => {
      const dishes: AiDish[] = RecommendService.getLocalRecommendations(0, 1, 1, [], [], true, 'balanced');
      expect(dishes.length).assertEqual(3);
      const seen: string[] = [];
      for (const d of dishes) {
        expect(seen.indexOf(d.name)).assertEqual(-1);
        seen.push(d.name);
      }
    });

    it('同样的输入两次应得到同样的结果（确定性）', 0, () => {
      const a: AiDish[] = RecommendService.getLocalRecommendations(0, 1, 1, [1], [], true, 'balanced');
      const b: AiDish[] = RecommendService.getLocalRecommendations(0, 1, 1, [1], [], true, 'balanced');
      expect(a.length).assertEqual(b.length);
      for (let i = 0; i < a.length; i++) {
        expect(a[i].name).assertEqual(b[i].name);
      }
    });

    it('换一批（offset 变化）后不应返回完全相同的三道', 0, () => {
      const first: AiDish[] = RecommendService.getLocalRecommendations(0, 1, 1, [], [], true, 'balanced');
      RecommendService.refreshOffsetMap['balanced'] = 1;
      const second: AiDish[] = RecommendService.getLocalRecommendations(0, 1, 1, [], [], true, 'balanced');
      RecommendService.refreshOffsetMap['balanced'] = 0;
      let same = 0;
      for (const d of second) {
        for (const f of first) {
          if (d.name === f.name) same++;
        }
      }
      expect(same < 3).assertTrue();
    });
  });

  describe('约束紧度单调性', () => {
    it('预算越宽松，合规池不应变小', 0, () => {
      const tight = RecommendService.analyzeConstraintsRaw(0, 1, 0, [], [], true, 'balanced');
      const loose = RecommendService.analyzeConstraintsRaw(0, 1, 2, [], [], true, 'balanced');
      expect(loose.poolSize >= tight.poolSize).assertTrue();
    });

    it('忌口越多，合规池不应变大', 0, () => {
      const none = RecommendService.analyzeConstraintsRaw(0, 1, 1, [], [], true, 'balanced');
      const many = RecommendService.analyzeConstraintsRaw(0, 1, 1, [0, 1, 2], [], true, 'balanced');
      expect(many.poolSize <= none.poolSize).assertTrue();
    });

    it('不触发冲突时应给出空选项列表', 0, () => {
      const analysis: ConflictAnalysis = RecommendService.analyzeConstraintsRaw(0, 1, 3, [], [], true, 'balanced');
      expect(analysis.triggered).assertFalse();
      expect(analysis.options.length).assertEqual(0);
    });
  });
}
