import { describe, it, expect } from '@ohos/hypium';
import {
  extractToolCalls, gateToolCalls, acceptedTools, acceptedCount,
  ToolCallRequest, ToolCallDecision, MAX_MODEL_CALLS, MAX_TOOL_REASON_LEN
} from '../main/ets/service/ToolCallGate';
import { ToolContext } from '../main/ets/service/ToolRegistry';

/**
 * ToolCallGateUnit — 模型工具提议闸门的纯逻辑测试（S5）
 *
 * 为什么这组测试重要
 * ----------------
 * S5 把"调哪个工具"的决定权交给了模型。这是本项目里**唯一一处让模型决定行为**的地方，
 * 所以闸门必须比别处更硬：只要它漏一条，模型就能做出与业务事实相反的结论
 * （例如用户说"家里没食材"，模型硬读冰箱，然后一本正经地说"你有 3 样食材"）。
 *
 * 全部是纯函数调用，不需要设备、不需要网络、不需要数据库。
 */

/** 造一个最小工具上下文（闸门只关心 hasNoIngredients） */
function ctx(hasNoIngredients: boolean, ingredients: string[] = []): ToolContext {
  return {
    candidates: [],
    ingredients: ingredients,
    hasNoIngredients: hasNoIngredients
  } as ToolContext;
}

function req(tool: string, reason: string = ''): ToolCallRequest {
  return { tool: tool, reason: reason } as ToolCallRequest;
}

export default function toolCallGateTest() {
  describe('ToolCallGate', () => {

    it('R1_未知工具被拒', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([req('db.drop')], ctx(false));
      expect(out.length).assertEqual(1);
      expect(out[0].accepted).assertFalse();
      expect(out[0].rejectReason.indexOf('工具不存在') >= 0).assertTrue();
    });

    it('R1_允许列表内的工具通过', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([req('history.query')], ctx(false));
      expect(out[0].accepted).assertTrue();
      expect(out[0].rejectReason).assertEqual('');
    });

    it('R3_超出单轮上限的部分被标记而不是静默丢弃', 0, () => {
      const many: ToolCallRequest[] = [
        req('dish.search'), req('cost.compare'), req('shopping.list'),
        req('history.query'), req('fridge.read')
      ];
      const out: ToolCallDecision[] = gateToolCalls(many, ctx(false, ['鸡蛋']));
      expect(out.length).assertEqual(5);
      expect(acceptedCount(out)).assertEqual(MAX_MODEL_CALLS);
      expect(out[MAX_MODEL_CALLS].accepted).assertFalse();
      expect(out[MAX_MODEL_CALLS].rejectReason.indexOf('上限') >= 0).assertTrue();
    });

    it('R4_同一工具重复提议只保留首次', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([
        req('cost.compare'), req('cost.compare')
      ], ctx(false));
      expect(acceptedCount(out)).assertEqual(1);
      expect(out[1].accepted).assertFalse();
      expect(out[1].rejectReason.indexOf('重复') >= 0).assertTrue();
    });

    it('R5_用户说没有食材时读冰箱被拒', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([req('fridge.read')], ctx(true));
      expect(out[0].accepted).assertFalse();
      expect(out[0].rejectReason.indexOf('没有食材') >= 0).assertTrue();
    });

    it('R5_有食材时读冰箱通过', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([req('fridge.read')], ctx(false, ['番茄', '鸡蛋']));
      expect(out[0].accepted).assertTrue();
    });

    it('R6_理由超长被截断到上限', 0, () => {
      const long: string = '为'.repeat(MAX_TOOL_REASON_LEN + 20);
      const out: ToolCallDecision[] = gateToolCalls([req('history.query', long)], ctx(false));
      expect(out[0].reason.length).assertEqual(MAX_TOOL_REASON_LEN);
    });

    it('解析_标准JSON可解析', 0, () => {
      const raw: string = '{"tool_calls":[{"tool":"history.query","reason":"判断是否首次"}]}';
      const out: ToolCallRequest[] = extractToolCalls(raw);
      expect(out.length).assertEqual(1);
      expect(out[0].tool).assertEqual('history.query');
    });

    it('解析_markdown围栏与前置噪声被剥离', 0, () => {
      const raw: string = '好的，我的判断如下：\n```json\n{"tool_calls":[{"tool":"cost.compare","reason":"算账"}]}\n```';
      const out: ToolCallRequest[] = extractToolCalls(raw);
      expect(out.length).assertEqual(1);
      expect(out[0].tool).assertEqual('cost.compare');
    });

    it('解析_非法JSON返回空数组而不是抛异常', 0, () => {
      const out: ToolCallRequest[] = extractToolCalls('完全不是 JSON');
      expect(out.length).assertEqual(0);
    });

    it('解析_缺少tool字段的条目被跳过', 0, () => {
      const raw: string = '{"tool_calls":[{"reason":"没有工具名"},{"tool":"dish.search"}]}';
      const out: ToolCallRequest[] = extractToolCalls(raw);
      expect(out.length).assertEqual(1);
      expect(out[0].tool).assertEqual('dish.search');
    });

    it('空提议时接受数为0（调用方据此走确定性计划）', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([], ctx(false));
      expect(out.length).assertEqual(0);
      expect(acceptedCount(out)).assertEqual(0);
      expect(acceptedTools(out).length).assertEqual(0);
    });

    it('通过的工具有序且保持模型提议顺序', 0, () => {
      const out: ToolCallDecision[] = gateToolCalls([
        req('history.query'), req('cost.compare')
      ], ctx(false));
      const tools: string[] = acceptedTools(out);
      expect(tools[0]).assertEqual('history.query');
      expect(tools[1]).assertEqual('cost.compare');
    });
  });
}
