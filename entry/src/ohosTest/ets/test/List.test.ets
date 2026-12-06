import aiPipelineTest from './AiPipelineTest.test';
import clarityTest from './ClarityTest.test';

/**
 * ohosTest 测试聚合入口。
 *
 * 说明：原先这里还聚合了一个 Ability.test.ets，但它的内容只是模板自带的
 * `expect('abc').assertContain('b')` —— 一个永远成立、不覆盖任何业务逻辑的
 * 占位断言，除了让测试报告多一行绿色之外没有任何作用，已删除。
 *
 * 真正需要设备侧跑的是 AI 链路校验逻辑；纯数据完整性（菜品库 ⇄ 详情表、
 * 食材分类唯一性）在 src/test/LocalUnit.test.ets 里，不需要设备。
 */
export default function testsuite() {
  aiPipelineTest();
  clarityTest();
}
