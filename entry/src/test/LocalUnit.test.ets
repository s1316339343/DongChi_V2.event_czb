import { describe, it, expect } from '@ohos/hypium';
import { getDishDetail, getDetailNames } from '../main/ets/service/DishDetailData';
import { LOCAL_DISHES } from '../main/ets/service/LocalDishes';
import { DishDetailInfo, NutritionInfo, CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS, DIET_LABELS } from '../main/ets/service/DishTypes';
import { INGREDIENT_CATEGORIES, IngredientCategory } from '../main/ets/service/IngredientCategories';

/**
 * LocalUnitTest — 本地数据完整性回归
 *
 * 这里只测**纯数据/纯函数**，不碰 UI、不碰网络、不碰数据库，因此可以在
 * DevEco 的本地单测里直接跑，不需要真机。
 *
 * 覆盖的是一类真实事故：菜品库增删一条，却忘了同步详情表；或者食材分类里
 * 同一个食材被塞进两个分类，导致选择器出现重复项。这类问题编译期发现不了，
 * 但会直接体现在用户看到的界面上。
 */
export default function localUnitTest() {
  describe('DishDetailData', () => {
    const names: string[] = getDetailNames();

    it('详情表应与菜品库一一对应', 0, () => {
      // 不写死具体条数：菜品库增删时，这条断言应该跟着变，而不是反过来要求
      // 人们去改一个魔法数字（历史上就因为写死 498，加一道菜要改四处文档）。
      expect(names.length).assertEqual(LOCAL_DISHES.length);
    });

    it('菜品库规模不应少于 400 道（防止误删分片）', 0, () => {
      expect(LOCAL_DISHES.length >= 400).assertTrue();
    });

    it('每道菜都应有可用的步骤与营养', 0, () => {
      let bad: string = '';
      for (const name of names) {
        const d: DishDetailInfo | null = getDishDetail(name);
        if (d === undefined) { bad = name; break; }
        // 组装结果 = 1 步备料 + 4 步通用做法
        if (d.steps.length !== 5) { bad = `${name}(步骤${d.steps.length})`; break; }
        if (!d.steps[0].startsWith('准备食材：')) { bad = `${name}(首步格式)`; break; }
        const n: NutritionInfo = d.nutrition;
        if (n.calories.length === 0 || n.protein.length === 0 || n.fat.length === 0 || n.carbs.length === 0) {
          bad = `${name}(营养不全)`;
          break;
        }
      }
      expect(bad).assertEqual('');
    });

    it('步骤文本不应出现空串', 0, () => {
      let empty: number = 0;
      for (const name of names) {
        for (const step of (getDishDetail(name) as DishDetailInfo).steps) {
          if (step.trim().length === 0) empty++;
        }
      }
      expect(empty).assertEqual(0);
    });
  });

  describe('DishTypes 共享常量', () => {
    it('四个标签数组长度应与选项数一致', 0, () => {
      expect(CATEGORY_NAMES.length).assertEqual(4);
      expect(TIME_LABELS.length).assertEqual(3);
      expect(BUDGET_LABELS.length).assertEqual(4);
      expect(DIET_LABELS.length).assertEqual(4);
    });

    it('标签文案不应为空', 0, () => {
      const all: string[] = CATEGORY_NAMES.concat(TIME_LABELS, BUDGET_LABELS, DIET_LABELS);
      let empty: number = 0;
      for (const s of all) {
        if (s.trim().length === 0) empty++;
      }
      expect(empty).assertEqual(0);
    });
  });

  describe('IngredientCategories', () => {
    it('应有 7 个食材分类且每个分类非空', 0, () => {
      expect(INGREDIENT_CATEGORIES.length).assertEqual(7);
      let emptyCats: number = 0;
      for (const c of INGREDIENT_CATEGORIES) {
        if (c.items.length === 0) emptyCats++;
      }
      expect(emptyCats).assertEqual(0);
    });

    it('同一食材不应出现在两个分类里', 0, () => {
      const seen: Map<string, string> = new Map();
      let dup: string = '';
      for (const c of INGREDIENT_CATEGORIES) {
        for (const item of c.items) {
          const prev: string | undefined = seen.get(item);
          if (prev !== undefined && prev !== c.name) {
            dup = `${item}(${prev} / ${c.name})`;
          }
          seen.set(item, c.name);
        }
      }
      expect(dup).assertEqual('');
    });

    it('分类名与图标都不应为空', 0, () => {
      let bad: number = 0;
      for (const c of INGREDIENT_CATEGORIES) {
        if (c.name.trim().length === 0 || c.icon.trim().length === 0) bad++;
      }
      expect(bad).assertEqual(0);
    });
  });
}
