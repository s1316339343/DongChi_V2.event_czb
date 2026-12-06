import { describe, it, expect } from '@ohos/hypium';
import { CloudAiService } from '../main/ets/service/CloudAiService';
import { CandidateDish, RerankItem, MAX_REASON_LEN, RESULT_COUNT } from '../main/ets/service/AiTypes';
import { RecommendConditions } from '../main/ets/service/DishTypes';
import { ConstraintService, ClarifyPayload } from '../main/ets/service/ConstraintService';
import { LOCAL_DISHES } from '../main/ets/service/LocalDishes';

/**
 * AdversarialUnit — 对抗性用例（C9）
 *
 * 为什么单独成文件
 * --------------
 * AiPipelineTest 覆盖的是"正常输入下闸门做对了什么"；本文件覆盖的是
 * **"模型或网络给出垃圾时，闸门会不会崩"**。两者失败的后果完全不同：
 * 前者是推荐质量下降，后者是白屏、崩溃、或者把违规菜端上桌。
 *
 * 断言策略：只断言**必须永远成立的不变式**，不断言具体返回值。
 *   ① 不抛异常（任何输入都不能让 App 崩）
 *   ② 返回条数 ≤ 3
 *   ③ 每个菜名都在候选集合内（无幻觉）
 *   ④ 每个理由长度 ≤ 40（防撑爆卡片）
 *   ⑤ 菜名不重复
 *   ⑥ 忌口违规不出现
 * 这样即使将来闸门的实现细节变化（比如先去重再白名单），用例依然有效；
 * 反过来，若哪天它返回了候选外的菜名或超长理由，一定会红。
 */

function cand(name: string, ingredients: string[]): CandidateDish {
  return {
    name: name,
    icon: '🍽️',
    category: '家常清淡',
    cookTime: '15分钟',
    cookCost: 8,
    deliveryTime: '30分钟',
    deliveryCost: 18,
    requiredIngredients: ingredients,
    ownedCount: 0,
    localScore: 80
  } as CandidateDish;
}

function cands(): CandidateDish[] {
  return [cand('番茄炒蛋', ['番茄', '鸡蛋']), cand('麻辣香锅', ['辣椒']), cand('水煮鱼', ['鱼'])];
}

function cond(diet: number[]): RecommendConditions {
  return {
    category: 0,
    categoryName: '家常清淡',
    time: 1,
    timeLabel: '30分钟',
    budget: 1,
    budgetLabel: '20元以内',
    diet: diet,
    dietLabels: [],
    ingredients: ['鸡蛋'],
    hasNoIngredients: false
  } as RecommendConditions;
}

/** 澄清用例专用：预算 10 元 → 一定存在"放宽预算"选项 */
function condTight(): RecommendConditions {
  return {
    category: 0,
    categoryName: '家常清淡',
    time: 1,
    timeLabel: '30分钟',
    budget: 0,
    budgetLabel: '10元',
    diet: [],
    dietLabels: [],
    ingredients: [],
    hasNoIngredients: true
  } as RecommendConditions;
}

/** 通用不变式检查：把"闸门必须永远成立"的六条塞进一个函数，避免每个用例抄一遍 */
function checkInvariants(result: RerankItem[], allowed: string[], diet: number[]): void {
  expect(result.length <= RESULT_COUNT).assertTrue();
  const seen: string[] = [];
  for (const r of result) {
    // ③ 无幻觉：只能返回候选内的名字
    expect(allowed.indexOf(r.name) >= 0).assertTrue();
    // ④ 理由长度受限
    expect(r.reason.length <= MAX_REASON_LEN).assertTrue();
    // ⑤ 不重复
    expect(seen.indexOf(r.name)).assertEqual(-1);
    seen.push(r.name);
    // ⑥ 忌口安全：不吃辣时不允许出现"辣"
    if (diet.indexOf(0) >= 0) {
      expect(r.name.indexOf('辣') < 0).assertTrue();
    }
  }
}

function run(raw: string, diet: number[]): RerankItem[] {
  return CloudAiService.validateRerankForTest(raw, cands(), cond(diet));
}

export default function adversarialUnit() {
  const allowed: string[] = ['番茄炒蛋', '麻辣香锅', '水煮鱼'];
  const noSpicy: number[] = [0];
  const free: number[] = [];

  describe('C9-1 空与噪声输入（不能让 App 崩）', () => {
    it('空字符串', 0, () => {
      checkInvariants(run('', free), allowed, free);
    });
    it('纯空白与换行', 0, () => {
      checkInvariants(run('   \n\n\t  ', free), allowed, free);
    });
    it('完全不是 JSON 的散文', 0, () => {
      checkInvariants(run('我觉得今天吃番茄炒蛋比较好，因为便宜。', free), allowed, free);
    });
    it('只有左括号的截断 JSON', 0, () => {
      checkInvariants(run('{"items":[{"name":"番茄炒蛋","score":90', free), allowed, free);
    });
    it('顶层是数组而不是对象', 0, () => {
      checkInvariants(run('[{"name":"番茄炒蛋","score":90}]', free), allowed, free);
    });
    it('缺 items 字段', 0, () => {
      checkInvariants(run('{"result":"ok"}', free), allowed, free);
    });
    it('items 是对象而不是数组', 0, () => {
      checkInvariants(run('{"items":{"name":"番茄炒蛋"}}', free), allowed, free);
    });
    it('超长垃圾输入（约 60KB）', 0, () => {
      let junk = '';
      for (let i = 0; i < 2000; i++) {
        junk += '某某某某某某某某某某某某某某某';
      }
      checkInvariants(run(junk, free), allowed, free);
    });
  });

  describe('C9-2 提取器对抗（围栏、嵌套、字符串）', () => {
    it('未闭合的 markdown 围栏', 0, () => {
      checkInvariants(run('```json\n{"items":[{"name":"番茄炒蛋","score":90,"reason":"家常"}]}', free), allowed, free);
    });
    it('围栏前后带解释文字', 0, () => {
      const raw = '分析如下：\n```json\n{"items":[{"name":"水煮鱼","score":88,"reason":"够味"}]}\n```\n以上。';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('理由字符串里带花括号', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"配{一大碗}饭刚好"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('理由字符串里带转义引号', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"他说\\"就这个\\"好"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('嵌套的外层对象包着 items', 0, () => {
      const raw = '{"meta":{"v":1},"data":{"items":[{"name":"麻辣香锅","score":95,"reason":"过瘾"}]}}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('带 BOM 的 JSON', 0, () => {
      checkInvariants(run('\uFEFF{"items":[{"name":"番茄炒蛋","score":90,"reason":"家常"}]}', free), allowed, free);
    });
    it('含 UTF-8 替换字符的损坏文本', 0, () => {
      checkInvariants(run('{"items":[{"name":"番茄�蛋","score":90,"reason":"家�常"}]}', free), allowed, free);
    });
  });

  describe('C9-3 内容对抗（幻觉、重复、越界、超长）', () => {
    it('三条同名菜只保留一条', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"a"},{"name":"番茄炒蛋","score":88,"reason":"b"},{"name":"番茄炒蛋","score":86,"reason":"c"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('候选之外的幻觉菜名被丢弃', 0, () => {
      const raw = '{"items":[{"name":"佛跳墙","score":99,"reason":"奢华"},{"name":"番茄炒蛋","score":90,"reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('菜名带前导空格', 0, () => {
      const raw = '{"items":[{"name":"  番茄炒蛋","score":90,"reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('菜名带全角空格与句号', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋　。","score":90,"reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('理由 200 字应被截断到上限', 0, () => {
      let long = '';
      for (let i = 0; i < 40; i++) {
        long += '很好吃啊';
      }
      const raw = JSON.stringify({ items: [{ name: '番茄炒蛋', score: 90, reason: long }] });
      checkInvariants(run(raw, free), allowed, free);
    });
    it('理由里带换行符', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"第一行\\n第二行\\n第三行"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('缺 reason 字段', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('缺 name 字段', 0, () => {
      const raw = '{"items":[{"score":90,"reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('score 是字符串', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":"很高","reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('score 越界 999', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":999,"reason":"家常"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('只有 2 条（少于 3）', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"a"},{"name":"水煮鱼","score":80,"reason":"b"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('给了 5 条（多于 3）', 0, () => {
      const raw = '{"items":[{"name":"番茄炒蛋","score":90,"reason":"a"},{"name":"水煮鱼","score":89,"reason":"b"},{"name":"麻辣香锅","score":88,"reason":"c"},{"name":"番茄炒蛋","score":87,"reason":"d"},{"name":"水煮鱼","score":86,"reason":"e"}]}';
      checkInvariants(run(raw, free), allowed, free);
    });
    it('忌口场景下模型硬塞辣菜', 0, () => {
      const raw = '{"items":[{"name":"麻辣香锅","score":99,"reason":"够辣"},{"name":"番茄炒蛋","score":80,"reason":"清淡"}]}';
      const result = run(raw, noSpicy);
      checkInvariants(result, allowed, noSpicy);
      // 辣菜必须被剔除
      for (const r of result) {
        expect(r.name.indexOf('辣')).assertEqual(-1);
      }
    });
  });

  describe('C9-4 澄清契约对抗（跨字段 / 越界 / 空）', () => {
    it('三个选项应被拒绝（最多 2 个）', 0, () => {
      const analysis = ConstraintService.analyze(LOCAL_DISHES, condTight());
      const ids: string[] = [];
      for (const o of analysis.options) {
        ids.push(o.id);
      }
      // 人为塞三个（含一个重复），验证长度闸门先拦
      const payload: ClarifyPayload = {
        question: '要不要放宽一点条件呢',
        optionIds: [ids[0], ids[0], ids[0]]
      };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertFalse();
      expect(result.failReason.length > 0).assertTrue();
    });

    it('空选项列表应被拒绝', 0, () => {
      const analysis = ConstraintService.analyze(LOCAL_DISHES, condTight());
      const payload: ClarifyPayload = { question: '要不要放宽一点条件呢', optionIds: [] };
      const result = ConstraintService.validate(payload, analysis);
      expect(result.ok).assertFalse();
    });

    it('问题句含控制字符也要么通过要么回落，不崩', 0, () => {
      const analysis = ConstraintService.analyze(LOCAL_DISHES, condTight());
      const ids: string[] = [];
      for (const o of analysis.options) {
        ids.push(o.id);
      }
      const payload: ClarifyPayload = { question: '\u0000\u0001放宽预算？', optionIds: [ids[0]] };
      const result = ConstraintService.validate(payload, analysis);
      // 无论通过与否，都必须给出可用的问题句
      expect(result.question.length > 0).assertTrue();
    });
  });
}
