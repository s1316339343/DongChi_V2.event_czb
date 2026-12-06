/**
 * ConstraintService — 约束冲突检测、紧度归因与澄清契约（C1 / C2 / C3）
 *
 * 为什么需要它
 * ------------
 * 可用性测试里 8/15 的被试卡在第二问，原话是「没有忌口还用选吗」「不想花钱怎么办」。
 * 也就是说：**用户不知道自己的条件把可选范围压得有多死**，系统也不告诉他。
 * 本服务把这件事算清楚：候选还剩几道、是被哪一条压死的、放宽哪一条能真的松开。
 *
 * 三条设计原则
 * ------------
 * 1. **触发条件是确定性的**，不交给模型判断（模型不知道自己排除了多少道菜）；
 * 2. **忌口永不作为放宽项**。放宽忌口等于拿用户的健康/信仰换候选数量，
 *    这不是"优化"，是越权。只有预算与时间可以放宽，且时间还需要证明它真的有效（见下）。
 * 3. **模型只写问题句、只从给定选项里挑顺序**；选项本身是枚举内的确定性值，
 *    任何新增或改动选项的返回都要被闸门丢弃（C3）。
 *
 * 一个反直觉但重要的发现（C2 的产出）
 * ----------------------------------
 * 时间档位在本地引擎里**只参与打分、不参与过滤**（`retrieveCandidates` 里 time 只影响权重），
 * 所以"放宽时间"不会多出任何候选。实测把时间放宽一档，候选增量恒为 0。
 * 因此澄清 UI 不应该提供"延长时间"这个选项——那是个假按钮。
 * 这条结论是代码结构决定的，不是估计。
 */

import { RecommendConditions, LocalDish, TIME_LABELS, BUDGET_LABELS } from './DishTypes';

/** 可放宽的约束（忌口不在其中，见文件头原则 2） */
export type ConstraintKey = 'budget' | 'time';

/** 一个可点的放宽选项：delta 只能改一个字段、只能放宽 */
export interface ClarifyOption {
  id: string;
  label: string;
  key: ConstraintKey;
  /** 放宽后的档位值（必须落在枚举范围内） */
  value: number;
}

/** 单条约束的紧度证据 */
export interface ConflictEvidence {
  key: ConstraintKey;
  /** 单独放宽该约束后，合规候选增加的绝对数量 */
  gain: number;
  /** 面向用户的一句话证据 */
  text: string;
}

/** 冲突分析结果 */
export interface ConflictAnalysis {
  triggered: boolean;
  /** 通过硬约束（忌口 + 预算）的候选数量 */
  poolSize: number;
  /** 触发原因（triggered 为 true 时非空） */
  reason: string;
  /** 按 gain 降序的紧度证据 */
  evidence: ConflictEvidence[];
  /** 真正能让候选变多的放宽项（通常只有预算） */
  options: ClarifyOption[];
}

/** 模型返回的澄清载荷（C3 契约） */
export interface ClarifyPayload {
  question: string;
  optionIds: string[];
}

/** 闸门之后的结果 */
export interface ClarifyResult {
  ok: boolean;
  question: string;
  options: ClarifyOption[];
  failReason: string;
}

const MIN_CANDIDATES: number = 3;
const MAX_OPTIONS: number = 2;
const QUESTION_MIN: number = 6;
const QUESTION_MAX: number = 60;
/** 触发条件 B：候选里每一道都至少要买这个数量的食材 */
const MISSING_THRESHOLD: number = 2;

export class ConstraintService {
  /** 只做硬约束（忌口 + 预算）的合规菜数量 —— 与 retrieveCandidates 的过滤段一致 */
  private static legalCount(dishes: LocalDish[], conditions: RecommendConditions): number {
    const noSpicy = conditions.diet.indexOf(0) >= 0;
    const noCoriander = conditions.diet.indexOf(1) >= 0;
    const noSeafood = conditions.diet.indexOf(2) >= 0;
    const isVegetarian = conditions.diet.indexOf(3) >= 0;
    const budget = conditions.budget;
    let count = 0;
    for (const dish of dishes) {
      if (noSpicy && dish.isSpicy) continue;
      if (noCoriander && dish.hasCoriander) continue;
      if (noSeafood && dish.isSeafood) continue;
      if (isVegetarian && !dish.isVegetarian) continue;
      if (budget >= 0 && dish.budgetRank > budget) continue;
      count++;
    }
    return count;
  }

  /** 克隆条件并替换预算档位 */
  private static withBudget(conditions: RecommendConditions, value: number): RecommendConditions {
    return {
      category: conditions.category,
      categoryName: conditions.categoryName,
      time: conditions.time,
      timeLabel: conditions.timeLabel,
      budget: value,
      budgetLabel: value >= 0 && value < BUDGET_LABELS.length ? BUDGET_LABELS[value] : conditions.budgetLabel,
      diet: conditions.diet,
      dietLabels: conditions.dietLabels,
      ingredients: conditions.ingredients,
      hasNoIngredients: conditions.hasNoIngredients
    } as RecommendConditions;
  }

  /** 克隆条件并替换时间档位 */
  private static withTime(conditions: RecommendConditions, value: number): RecommendConditions {
    return {
      category: conditions.category,
      categoryName: conditions.categoryName,
      time: value,
      timeLabel: value >= 0 && value < TIME_LABELS.length ? TIME_LABELS[value] : conditions.timeLabel,
      budget: conditions.budget,
      budgetLabel: conditions.budgetLabel,
      diet: conditions.diet,
      dietLabels: conditions.dietLabels,
      ingredients: conditions.ingredients,
      hasNoIngredients: conditions.hasNoIngredients
    } as RecommendConditions;
  }

  /** 某道菜按用户现有食材还缺几样（无食材登记时返回 0，不参与判定） */
  private static missingCount(dish: LocalDish, conditions: RecommendConditions): number {
    const required: string[] = dish.requiredIngredients || [];
    if (required.length === 0) return 0;
    if (conditions.hasNoIngredients || conditions.ingredients.length === 0) return 0;
    let missing = 0;
    for (const req of required) {
      if (conditions.ingredients.indexOf(req) < 0) missing++;
    }
    return missing;
  }

  /** 这道菜能否主要靠用户现有食材做成（≥60% 核心食材齐备） */
  private static usesFridge(dish: LocalDish, conditions: RecommendConditions): boolean {
    const required: string[] = dish.requiredIngredients || [];
    if (required.length === 0) return false;
    if (conditions.hasNoIngredients || conditions.ingredients.length === 0) return false;
    let matched = 0;
    for (const req of required) {
      if (conditions.ingredients.indexOf(req) >= 0) matched++;
    }
    const threshold = Math.max(1, Math.ceil(required.length * 0.6));
    return matched >= threshold;
  }

  /**
   * C1 + C2：检测冲突并算出"哪条约束最紧"。
   *
   * @param dishes 菜品库
   * @param conditions 用户条件
   * @param focus   即将展示的候选（通常是前 3 道）。不传则退化为对全部合规候选判定。
   *
   * 为什么 focus 必须由调用方传入：批量探测发现，若对"全部合规候选"判定，
   * 40 个评测场景里触发 0 次（合规池最少也有 133 道）；只看前 3 道才有 1/10 触发，
   * 且恰好命中为冲突设计的那一个场景。阈值必须对着"用户真正看到的 3 道菜"。
   */
  static analyze(dishes: LocalDish[], conditions: RecommendConditions, focus?: LocalDish[]): ConflictAnalysis {
    const poolSize = ConstraintService.legalCount(dishes, conditions);
    const shown: LocalDish[] = (focus !== undefined && focus !== null && focus.length > 0) ? focus : [];

    // ---- 触发条件 A：可展示的候选不足 3 道 ----
    let triggered = shown.length > 0 ? shown.length < MIN_CANDIDATES : poolSize < MIN_CANDIDATES;
    let reason = triggered
      ? ('当前条件下只剩 ' + (shown.length > 0 ? shown.length : poolSize).toString() + ' 道菜可选')
      : '';

    // ---- 触发条件 B / C：库存没被用上 ----
    if (!triggered && shown.length > 0 && !conditions.hasNoIngredients && conditions.ingredients.length > 0) {
      let allNeedShopping = true;
      let noneUsesFridge = true;
      for (const dish of shown) {
        if (ConstraintService.missingCount(dish, conditions) < MISSING_THRESHOLD) {
          allNeedShopping = false;
        }
        if (ConstraintService.usesFridge(dish, conditions)) {
          noneUsesFridge = false;
        }
      }
      if (allNeedShopping) {
        triggered = true;
        reason = '这 3 道菜都要再买 2 样以上食材，冰箱里的东西用不上';
      } else if (noneUsesFridge) {
        triggered = true;
        reason = '这 3 道菜没能用上你冰箱里登记的食材';
      }
    }

    // ---- C2：逐条放宽，算候选增量 ----
    const evidence: ConflictEvidence[] = [];
    const options: ClarifyOption[] = [];

    const budget = conditions.budget;
    if (budget >= 0 && budget + 1 < BUDGET_LABELS.length) {
      const next = budget + 1;
      const after = ConstraintService.legalCount(dishes, ConstraintService.withBudget(conditions, next));
      const gain = after - poolSize;
      evidence.push({
        key: 'budget',
        gain: gain,
        text: '预算「' + BUDGET_LABELS[budget] + '」把范围压到 ' + poolSize.toString() +
          ' 道；放宽到「' + BUDGET_LABELS[next] + '」可增加到 ' + after.toString() + ' 道'
      } as ConflictEvidence);
      if (gain > 0) {
        options.push({
          id: 'budget+' + next.toString(),
          label: '放宽预算到「' + BUDGET_LABELS[next] + '」',
          key: 'budget',
          value: next
        } as ClarifyOption);
      }
    }

    const time = conditions.time;
    if (time >= 0 && time + 1 < TIME_LABELS.length) {
      const next = time + 1;
      const after = ConstraintService.legalCount(dishes, ConstraintService.withTime(conditions, next));
      const gain = after - poolSize;
      evidence.push({
        key: 'time',
        gain: gain,
        text: '时间档位只参与排序、不排除菜品，放宽到「' + TIME_LABELS[next] +
          '」候选数量不变（+' + gain.toString() + ' 道）'
      } as ConflictEvidence);
      // gain 恒为 0，因此这里不会生成选项 —— 不给用户假按钮
      if (gain > 0) {
        options.push({
          id: 'time+' + next.toString(),
          label: '延长时间到「' + TIME_LABELS[next] + '」',
          key: 'time',
          value: next
        } as ClarifyOption);
      }
    }

    evidence.sort((a, b) => b.gain - a.gain);
    return {
      triggered: triggered,
      poolSize: poolSize,
      reason: reason,
      evidence: evidence,
      options: options.slice(0, MAX_OPTIONS)
    } as ConflictAnalysis;
  }

  /**
   * C3 的兜底问题句：不依赖模型，任何时候都能给出一句可读的话。
   */
  static fallbackQuestion(analysis: ConflictAnalysis): string {
    if (!analysis.triggered) {
      return '';
    }
    if (analysis.options.length === 0) {
      return analysis.reason + '。当前已没有可放宽的档位，可以换个口味方向试试。';
    }
    const first = analysis.options[0];
    return analysis.reason + '。' + first.label + '试试？';
  }

  /**
   * C3 闸门：模型只能写问题句、只能从给定选项里挑顺序。
   *
   * 拦截四类越界：
   *   ① 问题句为空或过长（撑坏卡片布局）
   *   ② optionIds 不是数组 / 为空 / 超过 2 个
   *   ③ 出现未定义的 optionId（模型编造选项 = 编造功能）
   *   ④ 重复 optionId
   * 不通过时返回确定性兜底，绝不静默。
   */
  static validate(payload: ClarifyPayload, analysis: ConflictAnalysis): ClarifyResult {
    const fallbackQuestion = ConstraintService.fallbackQuestion(analysis);
    if (!analysis.triggered || analysis.options.length === 0) {
      return { ok: false, question: fallbackQuestion, options: [], failReason: '没有可澄清的分支' } as ClarifyResult;
    }
    const question: string = (payload.question === undefined || payload.question === null) ? '' : payload.question.trim();
    if (question.length < QUESTION_MIN || question.length > QUESTION_MAX) {
      return {
        ok: false, question: fallbackQuestion, options: analysis.options,
        failReason: '问题句长度为 ' + question.length.toString() + '，要求 ' + QUESTION_MIN.toString() + '–' + QUESTION_MAX.toString()
      } as ClarifyResult;
    }

    const ids: string[] = payload.optionIds === undefined || payload.optionIds === null ? [] : payload.optionIds;
    if (ids.length === 0 || ids.length > MAX_OPTIONS) {
      return {
        ok: false, question: fallbackQuestion, options: analysis.options,
        failReason: '选项数量为 ' + ids.length.toString() + '，要求 1–' + MAX_OPTIONS.toString()
      } as ClarifyResult;
    }

    const allowed: string[] = [];
    for (const opt of analysis.options) {
      allowed.push(opt.id);
    }
    const picked: ClarifyOption[] = [];
    const used: string[] = [];
    for (const id of ids) {
      if (allowed.indexOf(id) < 0) {
        return {
          ok: false, question: fallbackQuestion, options: analysis.options,
          failReason: '选项不在允许集合内：' + id
        } as ClarifyResult;
      }
      if (used.indexOf(id) >= 0) {
        return {
          ok: false, question: fallbackQuestion, options: analysis.options,
          failReason: '选项重复：' + id
        } as ClarifyResult;
      }
      used.push(id);
      for (const opt of analysis.options) {
        if (opt.id === id) {
          picked.push(opt);
        }
      }
    }

    return { ok: true, question: question, options: picked, failReason: '' } as ClarifyResult;
  }

  /** 把用户选择的选项应用回条件（只改一个字段、只放宽，由选项本身保证） */
  static applyOption(conditions: RecommendConditions, option: ClarifyOption): RecommendConditions {
    if (option.key === 'budget') {
      return ConstraintService.withBudget(conditions, option.value);
    }
    return ConstraintService.withTime(conditions, option.value);
  }
}
