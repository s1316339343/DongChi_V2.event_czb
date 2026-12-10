// ========== 推荐编排：三段式管道（检索 → 重排 → 校验/降级）==========
// 本文件只负责"编排"与"本地确定性检索"；所有云端调用细节（提示词、流式、校验闸门）
// 都在 CloudAiService 里，两者通过 CandidateDish / RerankItem 这类显式结构通信。
import { common } from '@kit.AbilityKit';
import { Logger } from './Logger';
import { AiDish, LocalDish, RecommendConditions, RecommendResult, RecommendExplain, ScoredDish, CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS, DIET_LABELS } from './DishTypes';
import { LOCAL_DISHES } from './LocalDishes';
import { CloudAiService } from './CloudAiService';
import { CandidateDish, RerankItem, RerankResult } from './AiTypes';
import { DbService, DishActual } from './DbService';
import { ConstraintService, ConflictAnalysis } from './ConstraintService';
import { ToolOrchestrator, OrchestrationResult } from './ToolOrchestrator';
import { ToolContext } from './ToolRegistry';
import { ToolCallDecision } from './ToolCallGate';
import {
  PreferenceSignals, PreferenceSummary, prefBonus, summarize,
  emptySignals, MAX_PREF_BONUS
} from './PreferenceInsight';

// ========== 用户偏好画像（P1：个性化反馈闭环）==========
// 从收藏 + 最近决策记录聚合而来，用于注入 AI prompt 与本地推荐打分
interface UserPreferenceProfile {
  favoritedDishes: string[];   // 收藏的菜名
  recentDishes: string[];      // 最近决策中出现过的菜名
  categoryCounts: number[];    // 最近决策的口味偏好计数（长度 4）
  timeCounts: number[];        // 时间偏好计数（长度 3）
  budgetCounts: number[];      // 预算偏好计数（长度 4）
  /** S6：有效决策样本数（"已学习 N 次"） */
  decisionCount: number;
  /** S6：D5 实测自做成本均值（0 = 没有实测数据） */
  actualCostAvg: number;
  /** S6：实测样本条数 */
  actualSamples: number;
}

/** S6：把画像压成信号层输入（纯函数层只认这一份结构） */
function signalsOf(profile: UserPreferenceProfile | null): PreferenceSignals {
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
}

// ========== 推荐服务 ==========

/**
 * 推荐管道的阶段，供 UI 做「思考过程可视化」。
 * 顺序就是真实执行顺序：本地检索 → 云端重排 → 结构校验（失败则降级）。
 */
export enum RecommendStage {
  /** 本地结构化检索：忌口/预算硬过滤 + 多维打分，产出必然合规的候选 */
  RETRIEVE = 0,
  /** 云端语义重排：模型只在候选集合内排序并写个性化理由 */
  RERANK = 1,
  /** 结构校验：白名单 + 二次忌口 + 分数夹取 + 数值回填本地 */
  VALIDATE = 2,
  /** 降级：AI 不可用，回退本地引擎（功能不中断） */
  FALLBACK = 3
}

/** 阶段回调：stage 为当前阶段，detail 是给用户看的一句话说明 */
type StageListener = (stage: RecommendStage, detail: string) => void;

/** 流式增量回调：模型每吐出一段文本触发一次 */
type TokenListener = (delta: string) => void;

export class RecommendService {
  // "换一批"偏移计数器（每个优先级独立维护，切换标签时不互相干扰）
  public static refreshOffsetMap: Record<string, number> = {
    'balanced': 0,
    'time_budget': 0,
    'ingredients': 0
  };

  /**
   * 送入云端重排的候选数量上限。
   * 太少会让模型没有语义发挥空间，太多则显著抬高 token 成本，12 是性价比折中。
   */
  private static readonly MAX_RERANK_CANDIDATES: number = 12;

  /**
   * 菜品形态规则：有序匹配，格式「形态:标记1,标记2,...」。
   * 顺序即优先级：先主食（蛋炒饭算主食，不算炒），再按烹饪方式，最后按品类。
   * 必须与 tools/eval/lib/engine.mjs 的 FORM_RULES 逐字一致（verify 会直接比对两侧）。
   *
   * 为什么从后缀改成规则：旧后缀表只覆盖 12 个结尾，499 道菜里 58.5% 落进兜底类，
   * 于是「鸡蛋羹 / 虾仁蒸蛋 / 肉末蒸蛋」被判成三种不同形态（S7 的 S42 场景暴露）。
   */
  private static readonly FORM_RULES: string[] = ['主食:饭,面,粉,粥,饼,饺,包,馒头,花卷,馍,馄饨,烧麦,米线,河粉', '汤羹:汤,羹', '凉菜:沙拉,凉拌', '蒸:蒸', '炒:炒,爆,溜,熘,煸', '炖煮:炖,焖,煲,煮,汆,涮,煨,干锅,砂锅,回锅', '煎烤:煎,炸,烤,铁板,手抓', '烧卤:红烧,卤,酱,烧,烩,白灼', '甜品:奶昔,酸奶,奶碗,布丁,甜,杯'];
  /** 每种形态在候选窗口里最多占几个名额 */
  private static readonly FORM_QUOTA: number = 2;

  /**
   * 读取某优先级的轮换偏移量。
   * priority 是 string（public API 无法用联合类型约束），直接索引 Record 可能得到
   * undefined 并参与取模运算产生 NaN，最终导致取到 undefined 菜品而抛异常，
   * 被上层 catch 后静默降级为内置兜底菜。这里统一兜底为 0。
   */
  private static offsetFor(priority: string): number {
    const value: number | undefined = RecommendService.refreshOffsetMap[priority];
    if (value === undefined || !Number.isFinite(value) || value < 0) {
      return 0;
    }
    return value;
  }

  // ========== 用户偏好画像（P1：个性化反馈闭环）==========
  // 内存缓存；profileDirty 为 true（用户收藏变化）时从数据库重建
  private static cachedProfile: UserPreferenceProfile | null = null;

  /**
   * 加载用户偏好画像（收藏菜品 + 最近 5 次决策记录）
   * 失败时返回空画像，不影响推荐主流程
   */
  /**
   * S6：给界面用的画像摘要（"已学习 N 次" + 每条加权的人话解释）。
   * 读库失败返回空摘要而不是抛异常——画像不该让推荐页白屏。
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

  static async loadProfile(context: common.Context): Promise<UserPreferenceProfile> {
    if (RecommendService.cachedProfile !== null && !RecommendService.profileDirty) {
      return RecommendService.cachedProfile;
    }
    const emptyProfile: UserPreferenceProfile = {
      favoritedDishes: [],
      recentDishes: [],
      categoryCounts: [0, 0, 0, 0],
      timeCounts: [0, 0, 0],
      budgetCounts: [0, 0, 0, 0],
      decisionCount: 0,
      actualCostAvg: 0,
      actualSamples: 0
    };
    try {
      const favorites = await DbService.getAllFavorites(context);
      const favoritedDishes: string[] = [];
      for (const f of favorites) {
        if (favoritedDishes.indexOf(f.dishName) < 0) {
          favoritedDishes.push(f.dishName);
        }
      }
      const recent = await DbService.getRecentDecisions(context, 5);
      const recentDishes: string[] = [];
      const categoryCounts: number[] = [0, 0, 0, 0];
      const timeCounts: number[] = [0, 0, 0];
      const budgetCounts: number[] = [0, 0, 0, 0];
      for (const r of recent) {
        if (r.category >= 0 && r.category < 4) {
          categoryCounts[r.category]++;
        }
        if (r.time >= 0 && r.time < 3) {
          timeCounts[r.time]++;
        }
        if (r.budget >= 0 && r.budget < 4) {
          budgetCounts[r.budget]++;
        }
        try {
          const dishes: Array<Record<string, string>> = JSON.parse(r.results) as Array<Record<string, string>>;
          for (const d of dishes) {
            const name = String(d['name'] || '');
            if (name !== '' && recentDishes.indexOf(name) < 0) {
              recentDishes.push(name);
            }
          }
        } catch (_) {
          // 单条记录解析失败忽略
        }
      }
      // S6：把 D5 的真实成本也纳入画像——它既是展示项，也是"估算 vs 实测"的活证据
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
      };
    } catch (error) {
      // 只返回空画像，不写入缓存：否则一次瞬时 DB 异常会把"无个性化"永久缓存下来，
      // 直到用户去收藏/决策页面触发 markProfileDirty 才能恢复
      Logger.error('加载偏好画像失败，本次使用空画像' + JSON.stringify(error));
      return emptyProfile;
    }
    RecommendService.profileDirty = false;
    return RecommendService.cachedProfile;
  }

  /**
   * 返回推荐结果及来源标识
   * 优先调用 AI 模型（云端重排），失败时自动降级本地推荐引擎
   *
   * @param onStage 阶段回调（可空）。传了就按 RETRIEVE→RERANK→VALIDATE/FALLBACK 逐段汇报
   * @param onToken 流式增量回调（可空）。传了就启用真流式，UI 可实时显示模型输出
   */
  static async getRecommendations(
    context: common.Context,
    category: number,
    time: number,
    budget: number,
    diet: number[],
    ingredients: string[] = [],
    hasNoIngredients: boolean = false,
    priority: string = 'balanced',
    userNote: string = '',
    onStage: StageListener | null = null,
    onToken: TokenListener | null = null
  ): Promise<RecommendResult> {
    // P1：加载用户偏好画像（收藏 + 历史决策），用于本地加分与云端重排的上下文
    const profile = await RecommendService.loadProfile(context);
    const conditions = RecommendService.buildConditions(
      category, time, budget, diet, ingredients, hasNoIngredients);

    // ===== 第一段：本地结构化检索（确定性，硬约束在此收敛） =====
    const retrieved = RecommendService.retrieveCandidates(conditions, priority, profile);
    if (onStage !== null) {
      onStage(RecommendStage.RETRIEVE,
        '从 ' + LOCAL_DISHES.length + ' 道菜中筛出 ' + retrieved.length + ' 道合规候选');
    }

    // 检索结果为空说明条件过严，直接降级到本地宽松挑选
    if (retrieved.length === 0) {
      const local = RecommendService.pickAndExplain(retrieved, conditions, priority, profile);
      if (onStage !== null) {
        onStage(RecommendStage.FALLBACK, '没有同时满足全部条件的菜品，已放宽口味方向');
      }
      return {
        dishes: await RecommendService.applyUserActuals(context, local),
        isLocal: true,
        failReason: '没有同时满足全部忌口与预算条件的菜品，已放宽口味方向',
        explain: {
          totalDishes: LOCAL_DISHES.length,
          poolSize: 0,
          candidateCount: 0,
          gatePassed: local.length,
          rerankMs: 0,
          isLocal: true,
          failureReason: '没有同时满足全部忌口与预算条件的菜品'
        } as RecommendExplain
      } as RecommendResult;
    }

    // AI 开关关闭或未配置密钥 → 纯本地
    await CloudAiService.init(context);
    const enabled = await CloudAiService.isEnabled();
    const configured = await CloudAiService.isConfigured();
    if (!enabled || !configured) {
      const local = RecommendService.pickAndExplain(retrieved, conditions, priority, profile);
      if (onStage !== null) {
        onStage(RecommendStage.FALLBACK,
          enabled ? '尚未配置云端 AI 密钥' : '云端 AI 已在设置中关闭');
      }
      return {
        dishes: await RecommendService.applyUserActuals(context, local),
        isLocal: true,
        failReason: enabled ? '尚未配置云端 AI 密钥' : '云端 AI 已在设置中关闭',
        explain: {
          totalDishes: LOCAL_DISHES.length,
          poolSize: retrieved.length,
          candidateCount: retrieved.length,
          gatePassed: local.length,
          rerankMs: 0,
          isLocal: true,
          failureReason: enabled ? '尚未配置云端 AI 密钥' : '云端 AI 已在设置中关闭'
        } as RecommendExplain
      } as RecommendResult;
    }

    // ===== 第二段：云端语义重排 + 个性化理由（只在合规候选内排序） =====
    try {
      const candidates = RecommendService.toCandidateList(retrieved, conditions, priority);
      const summary = RecommendService.buildProfileSummary(profile);

      if (onStage !== null) {
        onStage(RecommendStage.RERANK,
          'AI 正在 ' + candidates.length + ' 道候选内重排并撰写理由');
      }

      await CloudAiService.init(context);
      const rerankStarted: number = Date.now();
      const rerank: RerankResult = await CloudAiService.rerankCandidates(
        conditions, candidates, summary, userNote, onToken);
      const rerankMs: number = Date.now() - rerankStarted;

      if (!rerank.ok || rerank.items.length === 0) {
        throw new Error(rerank.failReason.length > 0 ? rerank.failReason : '云端重排未返回有效结果');
      }

      const dishes = RecommendService.mergeRerankWithLocal(retrieved, rerank.items, conditions);
      if (dishes.length === 0) {
        throw new Error('云端重排结果未能匹配到任何候选菜品');
      }
      if (onStage !== null) {
        onStage(RecommendStage.VALIDATE,
          '校验通过 ' + dishes.length + ' 项 · 时间/成本/食材取自本地数据');
      }
      // 成功：清空降级提示标记，让下次真失败时仍能提示
      CloudAiService.resetDegradeNotice();
      return {
        dishes: await RecommendService.applyUserActuals(context, dishes),
        isLocal: false,
        explain: {
          totalDishes: LOCAL_DISHES.length,
          poolSize: retrieved.length,
          candidateCount: candidates.length,
          gatePassed: dishes.length,
          rerankMs: rerankMs,
          isLocal: false,
          failureReason: ''
        } as RecommendExplain
      } as RecommendResult;
    } catch (error) {
      // ===== 第三段：降级（断网 / 额度用尽 / 输出不合规） =====
      const errMsg = error instanceof Error ? error.message : JSON.stringify(error);
      Logger.error('云端 AI 重排失败，降级本地排序' + errMsg);
      const local = RecommendService.pickAndExplain(retrieved, conditions, priority, profile);
      if (onStage !== null) {
        onStage(RecommendStage.FALLBACK, errMsg);
      }
      return {
        dishes: await RecommendService.applyUserActuals(context, local),
        isLocal: true,
        failReason: errMsg,
        explain: {
          totalDishes: LOCAL_DISHES.length,
          poolSize: retrieved.length,
          candidateCount: retrieved.length,
          gatePassed: local.length,
          rerankMs: 0,
          isLocal: true,
          failureReason: errMsg
        } as RecommendExplain
      } as RecommendResult;
    }
  }

  /**
   * 第一段：本地结构化检索。
   *
   * 职责是**把不可信的生成空间收敛成可信的候选集**：忌口一票否决、
   * 预算与时间纳入评分，最终只把少量高相关候选交给云端模型重排。
   * 这样模型既无法推荐用户忌口的菜，也无法编造菜品库里不存在的菜。
   *
   * @returns 按本地评分降序的候选（含打分，供挑选与解释使用）
   */
  private static retrieveCandidates(
    conditions: RecommendConditions,
    priority: string,
    profile: UserPreferenceProfile | null
  ): ScoredDish[] {
    const category = conditions.category;
    const time = conditions.time;
    const budget = conditions.budget;
    const ingredients = conditions.ingredients;
    const hasNoIngredients = conditions.hasNoIngredients;

    const noSpicy = conditions.diet.indexOf(0) >= 0;
    const noCoriander = conditions.diet.indexOf(1) >= 0;
    const noSeafood = conditions.diet.indexOf(2) >= 0;
    const isVegetarian = conditions.diet.indexOf(3) >= 0;

    // 忌口与预算属硬约束：任何后续补充逻辑都不允许绕过
    const dietSafeDishes = LOCAL_DISHES.filter(dish => {
      if (noSpicy && dish.isSpicy) return false;
      if (noCoriander && dish.hasCoriander) return false;
      if (noSeafood && dish.isSeafood) return false;
      if (isVegetarian && !dish.isVegetarian) return false;
      if (budget >= 0 && dish.budgetRank > budget) return false;
      return true;
    });

    // 权重只依赖 priority，放在循环外计算
    let weightCategory = 40;
    let weightTime = 30;
    let weightBudget = 30;
    let weightIngredient = 30;
    if (priority === 'time_budget') {
      weightCategory = 20;
      weightTime = 60;
      weightBudget = 60;
      weightIngredient = 5;
    } else if (priority === 'ingredients') {
      weightCategory = 20;
      weightTime = 5;
      weightBudget = 5;
      weightIngredient = 100;
    }

    const scored: ScoredDish[] = dietSafeDishes.map(dish => {
      let score = 0;

      if (dish.category === category) {
        score += weightCategory;
      } else {
        score += Math.round(weightCategory * 0.25);
      }

      if (time < 0) {
        score += weightTime;
      } else if (dish.timeRank === time) {
        score += weightTime;
      } else if (dish.timeRank < time) {
        score += Math.round(weightTime * 0.5);
      } else {
        score += Math.round(weightTime * 0.15);
      }

      if (budget < 0) {
        score += weightBudget;
      } else if (dish.budgetRank <= budget) {
        score += weightBudget;
      } else {
        score += Math.round(weightBudget * 0.15);
      }

      let matchRate = 0;
      if (hasNoIngredients) {
        matchRate = 0;
      } else {
        matchRate = RecommendService.ingredientMatchRate(dish.requiredIngredients, ingredients);
      }
      score += Math.round(matchRate * weightIngredient);

      if (priority === 'time_budget' && time >= 0 && budget >= 0) {
        if (dish.timeRank < time) {
          score += (time - dish.timeRank) * 20;
        }
        if (dish.budgetRank < budget) {
          score += (budget - dish.budgetRank) * 15;
        }
      } else if (priority === 'ingredients') {
        if (!hasNoIngredients && matchRate >= 1) {
          score += 40;
        } else if (matchRate >= 0.75) {
          score += 15;
        }
        if (hasNoIngredients) {
          score += Math.max(0, (10 - dish.requiredIngredients.length)) * 5;
        }
      } else if (priority === 'balanced') {
        let goodCount = 0;
        if (dish.category === category) goodCount++;
        if (dish.timeRank <= time || time < 0) goodCount++;
        if (dish.budgetRank <= budget || budget < 0) goodCount++;
        if (matchRate >= 0.6) goodCount++;
        if (goodCount >= 3) score += 25;
        if (goodCount >= 4) score += 15;
      }

      // S6：偏好加成走纯函数（隐式统计 ≥2 次才加权、封顶 10 分；收藏单独 +8，不计入上限）。
      // 上限在这里是硬保证：偏好永远翻不掉忌口/预算这类硬约束结论。
      if (profile !== null) {
        score += prefBonus(signalsOf(profile), dish.category, dish.timeRank,
          dish.budgetRank, dish.name);
      }

      return { dish: dish, score: score, matchRate: matchRate } as ScoredDish;
    });

    // 【tie-break】同分并列时必须有一个显式、可解释的依据。
    // 实测：最高分并列中位数 23 道、最多 131 道。此前的做法是只按 score 排序，
    // 同分先后完全由 sort 稳定性（即菜品库的声明顺序）决定 —— 那个顺序是作者按
    // 常见度排列的，隐含有意义，但不显式、不可解释，且任何人往文件中间插一道菜
    // 都会改变推荐结果。
    // 现在：分数降序 → 食材匹配度降序 → 其余保持原顺序（保留人工排列的常见度优先级）。
    // 注意：曾经试过"同分取更便宜的"，实测把命中率从 0.133 压到 0.042 —— 便宜不是"想吃"
    // 的好代理，这个教训记在这里，避免以后有人再走一遍。
    scored.sort((a, b) => {
      if (b.score !== a.score) {
        return b.score - a.score;
      }
      return b.matchRate - a.matchRate;
    });
    return scored;
  }

  /** 把打分结果转成送给云端重排的精简候选结构 */
  private static toCandidateList(
    scored: ScoredDish[],
    conditions: RecommendConditions,
    priority: string = 'balanced'
  ): CandidateDish[] {
    const limit = Math.min(scored.length, RecommendService.MAX_RERANK_CANDIDATES);
    const list: CandidateDish[] = [];
    // "换一批"的偏移量必须对云端路径同样生效。
    // 本地降级路径用 offset 轮换，云端路径原本直接取前 12 名 —— 结果就是配好 Key 之后
    // 点"换一批"，送给模型的候选和提示词一字不差，模型大概率返回同样三道菜，
    // 用户会认为按钮坏了。这里让候选窗口按偏移量滑动（超出尾部则绕回补齐）。
    const offset: number = scored.length > limit
      ? RecommendService.offsetFor(priority) % scored.length
      : 0;

    // 【同形态配额】修复前直接取前 12 名，而"同分类 + 同时间档 + 同预算档"的菜分数完全相同，
    // 于是 12 个候选里可能挤进 4 道排骨汤 + 2 道鸡汤（实测场景 S19）。
    // 模型再怎么被要求"多样化"，也只能在这个同质清单里挑 —— 所以要在候选生成这一层就分散。
    const picked: ScoredDish[] = [];
    const usedNames: Set<string> = new Set<string>();
    const formCount: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < scored.length && picked.length < limit; i++) {
      const item = scored[(offset + i) % scored.length];
      if (usedNames.has(item.dish.name)) {
        continue;
      }
      const form = RecommendService.formOf(item.dish.name);
      const current: number | undefined = formCount.get(form);
      const used: number = current === undefined ? 0 : current;
      // S13：兜底类（家常）豁免配额 —— 它是「没有明确烹饪方式」的收容类，
      // 若也限流会过度压缩候选池（实测候选覆盖率 0.300 → 0.217），得不偿失。
      if (form !== '家常' && used >= RecommendService.FORM_QUOTA) {
        continue;
      }
      usedNames.add(item.dish.name);
      formCount.set(form, used + 1);
      picked.push(item);
    }

    for (const item of picked) {
      const dish = item.dish;
      let owned = 0;
      if (!conditions.hasNoIngredients) {
        for (const req of dish.requiredIngredients) {
          if (conditions.ingredients.indexOf(req) >= 0) {
            owned++;
          }
        }
      }
      list.push({
        name: dish.name,
        icon: dish.icon,
        category: CATEGORY_NAMES[dish.category] || '',
        cookTime: dish.cookTime,
        cookCost: dish.cookCost,
        deliveryTime: dish.deliveryTime,
        deliveryCost: dish.deliveryCost,
        requiredIngredients: dish.requiredIngredients,
        ownedCount: owned,
        localScore: item.score
      } as CandidateDish);
    }
    return list;
  }

  /**
   * 菜品形态：按有序规则匹配（先主食，再烹饪方式，最后品类），兜底为「家常」。
   * 与 tools/eval/lib/engine.mjs 的 formOf 逐字对应。
   */
  private static formOf(name: string): string {
    for (const rule of RecommendService.FORM_RULES) {
      const sep: number = rule.indexOf(':');
      const label: string = rule.substring(0, sep);
      const marks: string[] = rule.substring(sep + 1).split(',');
      for (const m of marks) {
        if (name.indexOf(m) >= 0) {
          return label;
        }
      }
    }
    return '家常';
  }

  /** 生成给模型的用户画像摘要（自然语言，控制长度） */
  private static buildProfileSummary(profile: UserPreferenceProfile | null): string {
    if (profile === null) {
      return '';
    }
    const parts: string[] = [];
    if (profile.favoritedDishes.length > 0) {
      const favs = profile.favoritedDishes.slice(0, 6);
      parts.push('收藏过' + favs.join('、'));
    }
    let maxIdx = -1;
    let maxVal = 0;
    for (let i = 0; i < profile.categoryCounts.length; i++) {
      if (profile.categoryCounts[i] > maxVal) {
        maxVal = profile.categoryCounts[i];
        maxIdx = i;
      }
    }
    if (maxIdx >= 0 && maxVal > 0) {
      parts.push('最常选的口味方向是' + (CATEGORY_NAMES[maxIdx] || ''));
    }
    return parts.join('；');
  }

  /**
   * 把云端重排结果合并回本地数据。
   *
   * 关键设计：**只采纳模型的排序与理由，所有数值（时间/成本/食材）仍取自本地数据**。
   * 这样即使模型对价格或耗时的判断有偏差，也不会污染最终展示的事实信息。
   */
  private static mergeRerankWithLocal(
    scored: ScoredDish[],
    items: RerankItem[],
    conditions: RecommendConditions
  ): AiDish[] {
    const byName = new Map<string, LocalDish>();
    for (const item of scored) {
      byName.set(item.dish.name, item.dish);
    }

    const result: AiDish[] = [];
    for (const item of items) {
      const local = byName.get(item.name);
      if (local === undefined) {
        continue;
      }
      const dish = RecommendService.cloneLocalDish(local);
      dish.reason = item.reason;
      // 食材是否齐备由本地规则判定，不由模型决定
      dish.hasIngredients = conditions.hasNoIngredients ? false :
        RecommendService.hasRequiredIngredients(dish.requiredIngredients, conditions.ingredients);
      result.push(dish as AiDish);
    }
    return result;
  }

  /**
   * 本地挑选 + 模板理由（降级路径与本地推荐共用）。
   *
   * 先按偏移量做"换一批"轮换，再用本地食材匹配情况生成理由，
   * 全程不改写 LOCAL_DISHES 中的共享对象。
   */
  private static pickAndExplain(
    scored: ScoredDish[],
    conditions: RecommendConditions,
    priority: string,
    profile: UserPreferenceProfile | null
  ): AiDish[] {
    const hasNoIngredients = conditions.hasNoIngredients;
    const category = conditions.category;
    const ingredients = conditions.ingredients;

    const selected: LocalDish[] = [];
    const usedNames = new Set<string>();

    const pickUnique = (predicate: (d: LocalDish) => boolean, count: number): void => {
      let eligible = 0;
      for (let i = 0; i < scored.length; i++) {
        if (predicate(scored[i].dish)) eligible++;
      }
      if (eligible === 0) return;
      const offset = RecommendService.offsetFor(priority) % eligible;
      let seen = 0;
      for (let i = 0; i < scored.length; i++) {
        if (selected.length >= count) break;
        const dish = scored[i].dish;
        if (!predicate(dish)) continue;
        const idx = seen;
        seen++;
        if (idx < offset) continue;
        if (usedNames.has(dish.name)) continue;
        usedNames.add(dish.name);
        selected.push(dish);
      }
    };

    pickUnique((d: LocalDish) => d.category === category, 5);
    pickUnique((d: LocalDish) => d.category !== category, 5);

    if (selected.length < 3 && scored.length > 0) {
      const offset = RecommendService.offsetFor(priority) % scored.length;
      for (let i = 0; i < scored.length; i++) {
        if (selected.length >= 3) break;
        const dish = scored[(offset + i) % scored.length].dish;
        if (usedNames.has(dish.name)) continue;
        usedNames.add(dish.name);
        selected.push(dish);
      }
    }

    const result = selected.slice(0, 3).map(d => RecommendService.cloneLocalDish(d));

    result.forEach((dish, index) => {
      // 【P0 修复】食材齐备标志必须在这里统一算出来。
      // 此前只在 hasNoIngredients 分支里赋值（false），其余分支不赋值，
      // 而静态菜品库又把它硬编码成 false，导致本地推荐路径**永远**显示
      // "需要购买食材"，即使冰箱里食材齐全 —— 这直接打掉了"用冰箱剩料做菜"的主卖点。
      // 现在与云端路径 mergeRerankWithLocal 复用同一条判定规则。
      dish.hasIngredients = !hasNoIngredients &&
        RecommendService.hasRequiredIngredients(dish.requiredIngredients, ingredients);

      if (hasNoIngredients) {
        const noIngredientReasons = [
          '家里暂时没食材也没关系！这道菜只需基础调料就能做，快去采购吧',
          '无需特殊食材，基础调味料就能搞定，非常适合现买现做',
          '这道菜对食材要求低，简单买几样就能做出美味一餐'
        ];
        dish.reason = noIngredientReasons[index % noIngredientReasons.length];
      } else if (ingredients.length > 0) {
        const matchRate = RecommendService.ingredientMatchRate(dish.requiredIngredients, ingredients);
        const missing = dish.requiredIngredients.filter(r => ingredients.indexOf(r) < 0);
        if (matchRate >= 0.8) {
          dish.reason = missing.length > 0
            ? '你家里已有大部分食材，只需补买' + missing.join('、') + '就能做！'
            : '所需食材家里全都有，直接开做！';
        } else if (matchRate >= 0.4) {
          dish.reason = '家里有部分食材，再买' + missing.join('、') + '就能复刻这道美味';
        } else if (!dish.reason || dish.reason.length === 0) {
          const reasons = [
            '这道菜非常适合你今天的条件，快试试吧！',
            '简单易做又美味，强烈推荐！',
            '营养美味，轻松搞定一餐'
          ];
          dish.reason = reasons[index % reasons.length];
        }
      }
    });

    return result as AiDish[];
  }

  /**
   * 构建条件对象
   */
  private static buildConditions(
    category: number,
    time: number,
    budget: number,
    diet: number[],
    ingredients: string[] = [],
    hasNoIngredients: boolean = false
  ): RecommendConditions {
    return {
      category,
      categoryName: CATEGORY_NAMES[category] || '家常清淡',
      time,
      timeLabel: time >= 0 ? TIME_LABELS[time] : '无限制',
      budget,
      budgetLabel: budget >= 0 ? BUDGET_LABELS[budget] : '无限制',
      diet,
      dietLabels: diet.map(i => DIET_LABELS[i]),
      ingredients,
      hasNoIngredients
    };
  }

  // 说明：早期"一次裸调用"版本在这片位置有 buildPrompt / parseAiResponse / normalizeDish
  // 等方法，它们把模型吐出的菜名与价格原样信以为真。改成「检索增强 + 受约束重排」后
  // 这些职责被拆走，空壳注释于本次清理中删除，避免误导阅读者以为代码丢了：
  //   提示词构造 → CloudAiService.buildSystemPrompt / buildRerankPrompt
  //   响应解析   → CloudAiService.extractJsonObject（括号配对扫描）
  //   字段校验   → CloudAiService.validateRerank（白名单 + 二次忌口 + 分数夹取）
  //   数值填充   → 本文件 mergeRerankWithLocal（一律取自本地数据）

  // ========== 本地推荐引擎 ==========

  /**
   * 克隆本地菜品为独立副本（P0 修复）
   * 本地引擎会改写 hasIngredients/reason 等字段，直接在 LOCAL_DISHES 共享对象上修改
   * 会污染全局菜品库，导致多次推荐、不同条件之间互相串数据。
   * 现在只在最终选中菜品时克隆（约 3 次/次推荐），打分阶段只读取原对象。
   */
  private static cloneLocalDish(dish: LocalDish): LocalDish {
    const copy: LocalDish = {
      name: dish.name,
      icon: dish.icon,
      time: dish.time,
      cost: dish.cost,
      difficulty: dish.difficulty,
      // 静态菜品库不再存储该字段（由 pickAndExplain / mergeRerankWithLocal 运行时赋值），
      // 克隆时先给安全默认值，避免 undefined 泄漏到 UI 的 if (dish.hasIngredients) 判断。
      hasIngredients: dish.hasIngredients === undefined ? false : dish.hasIngredients,
      cookTime: dish.cookTime,
      deliveryTime: dish.deliveryTime,
      cookCost: dish.cookCost,
      deliveryCost: dish.deliveryCost,
      reason: dish.reason,
      requiredIngredients: dish.requiredIngredients.slice(),
      category: dish.category,
      isSpicy: dish.isSpicy,
      hasCoriander: dish.hasCoriander,
      isSeafood: dish.isSeafood,
      isVegetarian: dish.isVegetarian,
      timeRank: dish.timeRank,
      budgetRank: dish.budgetRank
    } as LocalDish;
    return copy;
  }

  /**
   * 判断用户是否拥有做某道菜所需的全部食材
   * 匹配规则：每道菜所需的"核心食材"中，用户拥有的数量 ≥ 总数量的 60% 即视为有食材
   */
  private static hasRequiredIngredients(
    required: string[],
    userIngredients: string[]
  ): boolean {
    if (userIngredients.length === 0) return false;
    if (required.length === 0) return true; // 无特殊食材要求（如速食产品）

    let matchCount = 0;
    for (const req of required) {
      if (userIngredients.indexOf(req) >= 0) {
        matchCount++;
      }
    }

    // 只要满足 60% 以上的核心食材就算有（允许少量缺少，reason 里提示补买）
    const threshold = Math.max(1, Math.ceil(required.length * 0.6));
    return matchCount >= threshold;
  }

  /**
   * 计算食材匹配度（0~1）
   */
  private static ingredientMatchRate(
    required: string[],
    userIngredients: string[]
  ): number {
    if (required.length === 0) return 1;
    if (userIngredients.length === 0) return 0;

    let matchCount = 0;
    for (const req of required) {
      if (userIngredients.indexOf(req) >= 0) {
        matchCount++;
      }
    }
    return matchCount / required.length;
  }

  /**
   * 本地推荐（降级路径）：复用同一套结构化检索与挑选逻辑，
   * 仅使用本地模板理由，不依赖云端。
   */
  public static getLocalRecommendations(
    category: number,
    time: number,
    budget: number,
    diet: number[],
    ingredients: string[] = [],
    hasNoIngredients: boolean = false,
    priority: string = 'balanced',
    profile: UserPreferenceProfile | null = null
  ): AiDish[] {
    const conditions = RecommendService.buildConditions(
      category, time, budget, diet, ingredients, hasNoIngredients);
    const scored = RecommendService.retrieveCandidates(conditions, priority, profile);
    return RecommendService.pickAndExplain(scored, conditions, priority, profile);
  }

  /**
   * 偏好缓存是否过期（用户收藏/取消收藏后设为 true，下次推荐时重新加载偏好）
   */
  public static profileDirty: boolean = false;

  /**
   * 标记偏好缓存需要刷新（用户收藏/取消收藏后调用）
   */
  public static markProfileDirty(): void {
    RecommendService.profileDirty = true;
  }

  /**
   * C1/C2 的唯一入口：页面不直接依赖 ConstraintService 与菜品库。
   *
   * 这里把"将要展示的候选"作为 focus 传下去 —— 冲突判定必须对着用户真正看到的几道菜，
   * 而不是对着整个合规池（后者实测在 40 个场景里触发 0 次）。
   */
  public static analyzeConstraints(
    conditions: RecommendConditions,
    priority: string = 'balanced',
    profile: UserPreferenceProfile | null = null
  ): ConflictAnalysis {
    const scored = RecommendService.retrieveCandidates(conditions, priority, profile);
    const focus: LocalDish[] = [];
    const limit = Math.min(3, scored.length);
    for (let i = 0; i < limit; i++) {
      focus.push(scored[i].dish);
    }
    return ConstraintService.analyze(LOCAL_DISHES, conditions, focus);
  }

  /**
   * 同 analyzeConstraints，但接受页面已经在用的原始参数 —— 避免页面自己拼 RecommendConditions
   * （拼错了不会报错，只会静默给出错误的紧度证据）。
   */
  /**
   * C5–C7 的页面入口：跑一遍确定性工具编排，返回轨迹给 UI。
   *
   * 为什么放在服务层：页面手里只有 Dish 视图模型，没有 AiDish；
   * 而工具需要 cookCost / deliveryCost / requiredIngredients 这些原始字段。
   * 在这里统一取一次本地推荐结果，页面只负责把轨迹上屏。
   */
  /**
   * D5：把用户回填的"实际花费/耗时"套到推荐结果上。
   *
   * 三条约束（都写在这里，避免以后被改坏）：
   *   1. **只覆盖成本与耗时，不动理由**——理由说的是"为什么选它"，与花多少钱无关；
   *   2. 一次批量读全表（getAllDishActuals），**不在循环里逐道查库**；
   *   3. 覆盖后必须把 cookCostFromUser 置 true，界面才会显示"来自你的记录"。
   *      少了这一步，用户回填的数据会混进"估算值"里，那等于骗人。
   */
  public static async applyUserActuals(context: common.Context, dishes: AiDish[]): Promise<AiDish[]> {
    if (dishes.length === 0) {
      return dishes;
    }
    let actuals: DishActual[] = [];
    try {
      actuals = await DbService.getAllDishActuals(context);
    } catch (e) {
      // 读不到实际记录不是错误：继续用估算值，但不要静默吞掉异常类型信息
      Logger.warn('RecommendService: 读取实际记录失败，继续使用估算值 ' +
        (e instanceof Error ? e.message : JSON.stringify(e)));
      return dishes;
    }
    if (actuals.length === 0) {
      return dishes;
    }
    const result: AiDish[] = [];
    for (const dish of dishes) {
      const hit: DishActual | undefined = actuals.find((a: DishActual) => a.dishName === dish.name);
      if (hit === undefined) {
        result.push(dish);
        continue;
      }
      const merged: AiDish = dish;
      merged.cookCost = Math.round(hit.cookCost * 10) / 10;
      merged.cost = merged.cookCost.toString() + '元';
      merged.cookTime = hit.cookMinutes.toString() + '分钟';
      merged.time = merged.cookTime;
      merged.cookCostFromUser = true;
      merged.userSamples = hit.samples;
      result.push(merged);
    }
    return result;
  }

  public static async runToolPass(
    context: common.Context,
    category: number,
    time: number,
    budget: number,
    diet: number[],
    ingredients: string[],
    hasNoIngredients: boolean,
    priority: string = 'balanced'
  ): Promise<OrchestrationResult> {
    const conditions = RecommendService.buildConditions(
      category, time, budget, diet, ingredients, hasNoIngredients);
    const candidates: AiDish[] = RecommendService.getLocalRecommendations(
      category, time, budget, diet, ingredients, hasNoIngredients, priority, null);
    const ctx: ToolContext = {
      context: context,
      candidates: candidates,
      ingredients: ingredients,
      hasNoIngredients: hasNoIngredients
    } as ToolContext;
    // S5：先问模型"这一轮要查什么"，闸门裁决后执行；没有提议（AI 未配置 / 模型不想调 /
    // 全部被闸门拒绝）时自动退回确定性计划。所以这条路径**永远不会因为 AI 而少做检查**。
    let proposal: ToolCallDecision[] = [];
    try {
      proposal = await CloudAiService.proposeToolCalls(
        conditions, ingredients, hasNoIngredients, candidates.length);
    } catch (err) {
      Logger.warn('RecommendService: 工具提议异常，走确定性计划 ' +
        (err instanceof Error ? err.message : JSON.stringify(err)));
      proposal = [];
    }
    return await ToolOrchestrator.runWithProposal(proposal, ctx);
  }

  public static analyzeConstraintsRaw(
    category: number,
    time: number,
    budget: number,
    diet: number[],
    ingredients: string[],
    hasNoIngredients: boolean,
    priority: string = 'balanced'
  ): ConflictAnalysis {
    const conditions = RecommendService.buildConditions(
      category, time, budget, diet, ingredients, hasNoIngredients
    );
    return RecommendService.analyzeConstraints(conditions, priority, null);
  }
}
