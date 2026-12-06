import { describe, it, expect } from '@ohos/hypium';
import { ToolRegistry, ToolContext, ToolResult } from '../main/ets/service/ToolRegistry';
import { ToolOrchestrator } from '../main/ets/service/ToolOrchestrator';
import { AiDish } from '../main/ets/service/DishTypes';

/**
 * ToolUnit — 工具层的纯逻辑测试（C5/C6，本地跑，不需要设备也不需要数据库）
 *
 * 为什么只测这四个工具 / 这一条计划：
 *   · cost.compare 与 shopping.list 是纯计算，最容易被改坏，也最值得钉住；
 *   · plan 是 C6 的"确定性"承诺——顺序与取舍不能随模型或随心情变；
 *   · fridge.read / history.query 要读数据库，属于设备侧行为，在这里硬造 Context
 *     等于测试一个假对象，没有意义，故不覆盖（已在清单里记为待设备验证）。
 */

function dish(name: string, cook: number, delivery: number, required: string[]): AiDish {
  return {
    name: name,
    icon: '🍽️',
    time: '15分钟',
    cost: cook.toString() + '元',
    difficulty: '⭐',
    cookTime: '15分钟',
    deliveryTime: '30分钟',
    cookCost: cook,
    deliveryCost: delivery,
    reason: '测试用',
    requiredIngredients: required
  } as AiDish;
}

function ctxOf(candidates: AiDish[], ingredients: string[], hasNoIngredients: boolean): ToolContext {
  return {
    candidates: candidates,
    ingredients: ingredients,
    hasNoIngredients: hasNoIngredients
  } as ToolContext;
}

export default function toolUnit() {
  describe('C5 成本对比（纯计算）', () => {
    it('自做更便宜时应报出节省金额', 0, () => {
      const ctx = ctxOf([dish('番茄炒蛋', 8, 18, ['番茄', '鸡蛋'])], [], true);
      const r: ToolResult = ToolRegistry.costCompare(ctx);
      expect(r.ok).assertTrue();
      expect(r.label.indexOf('可省 ¥10') >= 0).assertTrue();
    });

    it('没有候选时应明确失败而不是返回 0', 0, () => {
      const r: ToolResult = ToolRegistry.costCompare(ctxOf([], [], true));
      expect(r.ok).assertFalse();
      expect(r.label.indexOf('无法比较') >= 0).assertTrue();
    });
  });

  describe('C5 采购清单（纯计算）', () => {
    it('应扣除家里已有的、并对跨菜重复食材去重', 0, () => {
      const ctx = ctxOf([
        dish('番茄炒蛋', 8, 18, ['番茄', '鸡蛋', '葱']),
        dish('蛋炒饭', 6, 16, ['鸡蛋', '米饭', '葱'])
      ], ['鸡蛋'], false);
      const r: ToolResult = ToolRegistry.shoppingList(ctx);
      expect(r.ok).assertTrue();
      // 缺：番茄、葱、米饭 —— 鸡蛋已有，葱只应出现一次
      expect(r.detail.indexOf('鸡蛋')).assertEqual(-1);
      const parts: string[] = r.detail.split('、');
      expect(parts.length).assertEqual(3);
    });

    it('食材全都有时应直接说不需要再买', 0, () => {
      const ctx = ctxOf([dish('番茄炒蛋', 8, 18, ['番茄', '鸡蛋'])], ['番茄', '鸡蛋'], false);
      const r: ToolResult = ToolRegistry.shoppingList(ctx);
      expect(r.ok).assertTrue();
      expect(r.label.indexOf('不需要再买') >= 0).assertTrue();
    });
  });

  describe('C6 确定性编排计划', () => {
    it('有食材时才读冰箱', 0, () => {
      const withItems: string[] = ToolOrchestrator.plan(ctxOf([dish('a', 1, 2, ['x'])], ['x'], false));
      expect(withItems.indexOf('fridge.read') >= 0).assertTrue();
      const noItems: string[] = ToolOrchestrator.plan(ctxOf([dish('a', 1, 2, ['x'])], [], true));
      expect(noItems.indexOf('fridge.read')).assertEqual(-1);
    });

    it('没有候选时不跑成本与清单（没有账可算）', 0, () => {
      const steps: string[] = ToolOrchestrator.plan(ctxOf([], [], true));
      expect(steps.indexOf('cost.compare')).assertEqual(-1);
      expect(steps.indexOf('shopping.list')).assertEqual(-1);
      // 但检索与历史仍要跑：一个说明"为什么没有"，一个说明"这是不是第一次"
      expect(steps.indexOf('dish.search') >= 0).assertTrue();
      expect(steps.indexOf('history.query') >= 0).assertTrue();
    });

    it('未知工具名必须失败而不是静默', 0, () => {
      const r = ToolRegistry.dishSearch(ctxOf([], [], true));
      expect(r.ok).assertFalse();
    });
  });
}
