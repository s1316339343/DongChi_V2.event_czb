import { Logger } from '../service/Logger';
import { common } from '@kit.AbilityKit';
import { RecommendService, RecommendStage } from '../service/RecommendService';
import { PreferenceSummary } from '../service/PreferenceInsight';
import { OrchestrationResult } from '../service/ToolOrchestrator';
import { ToolTrace } from '../service/ToolRegistry';
import { ClarifyOption } from '../service/ConstraintService';
import { CloudAiService } from '../service/CloudAiService';
import { AiDish, RecommendExplain, CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS, DIET_LABELS } from '../service/DishTypes';
import { DbService, DecisionRecord, FavoriteDish } from '../service/DbService';
import { LOCAL_DISHES } from '../service/LocalDishes';
import { RecommendSpeaker, DishOverview } from '../service/TtsService';
import { Dish, DishResultData, dishToPayload } from '../model/DishModel';
import { ExternalLinkService } from '../service/ExternalLinkService';


@Entry
@Component
struct Recommend {
  // 接收参数
  @State category: number = 0;
  @State time: number = -1;
  @State budget: number = -1;
  @State diet: number[] = [];
  @State ingredients: string[] = [];
  @State hasNoIngredients: boolean = false;

  // 推荐菜品数据
  @State dishes: Dish[] = [];
  @State animTrigger: boolean = false;
  @State isLoading: boolean = true;
  @State isLocalRecommend: boolean = false;
  /** C1/C2：当前条件是否把候选压得太死（由 ConstraintService 确定性判定） */
  @State conflictHint: string = '';
  /** C4：可点的放宽选项（点击后放宽一个档位并重新推荐） */
  @State conflictOptions: ClarifyOption[] = [];
  /** C4：用户放宽条件后的确认提示（让"我点了"有可见反馈） */
  @State relaxedNote: string = '';
  @State priorityActive: string = 'balanced'; // 实际生效的优先级
  /** 预计算的条件摘要 — 避免每次渲染重复拼接字符串 */
  @State conditionSummary: string = '';
  /** 是否处于"AI 与本地推荐均失败"的硬编码兜底态 —— 此时不写入决策记录 */
  private isHardcodedFallback: boolean = false;
  /**
   * 用户自由补充的处境描述（如"两个人吃，冰箱里有鸡蛋番茄"）。
   * 这是云端重排最有价值的输入：结构化条件下无法表达的软信息都在这里，
   * 模型据此写出真正有针对性的推荐理由。
   */
  @State userNote: string = '';
  /** 补充说明输入区是否展开 */
  @State noteExpanded: boolean = false;
  /** U3：是否处于「决策详情」视图 */
  @State showDetail: boolean = false;

  // ====== AI 决策过程可视化（三阶段 + 流式输出） ======
  /** 当前阶段：1 本地检索 / 2 云端重排 / 3 结构校验；0 表示尚未开始 */
  @State stageCode: number = 0;
  /** 当前阶段的一句话说明（给用户看的"正在做什么"） */
  @State stageDetail: string = '';
  /** 当前阶段是否已失败（用于把 ⏳ 变成 ⚠️，而不是假装成功） */
  @State stageFailed: boolean = false;
  /** 模型流式输出的实时文本（只保留尾部，避免状态无限增长） */
  @State aiStreamText: string = '';
  /** F1：人话事件流（替代把原始 JSON 直接糊在屏幕上） */
  @State aiEvents: string[] = [];
  /** F1：原始返回默认折叠 */
  @State showRawStream: boolean = false;
  /** C7：工具调用轨迹（逐条上屏） */
  @State toolTraces: ToolTrace[] = [];
  /** C6：工具层是否发生过降级（有则显示提示，不静默） */
  @State toolsDegraded: boolean = false;
  /** S5：本轮有几条工具是模型提议并通过闸门的（0=纯计划执行） */
  @State toolModelCalls: number = 0;
  /** S6：偏好画像摘要（已学习次数 + 加权解释） */
  @State prefSummary: PreferenceSummary | null = null;
  /** S5：被闸门拒绝的提议（如实展示，不隐藏） */
  @State toolRejectNotes: string[] = [];
  /** F6：「为什么是这 3 道」漏斗数据（拆成原始字段，避免 build 里做对象判空） */
  @State exTotal: number = 0;
  @State exPool: number = 0;
  @State exCand: number = 0;
  @State exPassed: number = 0;
  @State exMs: number = 0;
  @State exLocal: boolean = false;
  @State exFail: string = '';
  @State showExplain: boolean = false;
  /** 已接收字符数，给用户"模型还在写"的量化感知 */
  @State aiStreamChars: number = 0;

  // 收藏状态映射
  @State favoritedMap: Record<string, boolean> = {};
  // 当前决策记录ID（保存后赋值，用于收藏关联）
  private currentDecisionId: number = -1;
  // P2 修复：本次会话是否已写入决策记录 — 只有首次推荐写一条，
  // "换一批"/切换优先级属于同一决策的多次刷新，不再重复写库（此前每次换一批都新增一条，
  // 导致决策日记和仪表盘统计被浏览行为灌水）
  private decisionRecordSaved: boolean = false;

  // ====== TTS 语音播报 ======
  @State ttsSpeaking: boolean = false;
  private recommendSpeaker: RecommendSpeaker = new RecommendSpeaker();
  /** 语音播报世代计数器 — 每次新请求递增，旧异步任务检测到不匹配则放弃播报 */
  private ttsGeneration: number = 0;

  // 标签文案统一取自 DishTypes 的共享常量，避免与 StepOne/StepTwo 等处出现第二份字面量
  categories: string[] = CATEGORY_NAMES;
  timeLabels: string[] = TIME_LABELS;
  budgetLabels: string[] = BUDGET_LABELS;
  dietLabels: string[] = DIET_LABELS;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params) {
      if (params['category'] !== undefined) this.category = params['category'] as number;
      if (params['time'] !== undefined) this.time = params['time'] as number;
      if (params['budget'] !== undefined) this.budget = params['budget'] as number;
      if (params['diet'] !== undefined) this.diet = params['diet'] as number[];
      if (params['ingredients'] !== undefined) this.ingredients = params['ingredients'] as string[];
      if (params['hasNoIngredients'] !== undefined) this.hasNoIngredients = params['hasNoIngredients'] as boolean;
    }

    // 初始化本地数据库
    this.initDatabase();

    // P2：每次进入页面重置"已写决策记录"标记（仅首次推荐写一条）
    this.decisionRecordSaved = false;

    // 通过 AI 获取推荐（每次页面进入都重置偏移，确保全新推荐）
    this.fetchAIRecommendations(undefined, true);
  }

  /**
   * 初始化本地数据库
   */
  async initDatabase(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      await DbService.init(context);
    } catch (error) {
      Logger.error('数据库初始化失败：' + JSON.stringify(error));
    }
  }

  /**
   * 自动语音播报推荐结果
   * @param generation 调用时的世代号，用于检测并发失效
   */
  async speakRecommendations(generation: number): Promise<void> {
    if (this.dishes.length === 0) {
      return;
    }
    // 如果世代已过期（新的优先级切换已经发生），放弃播报
    if (generation !== this.ttsGeneration) {
      return;
    }
    try {
      this.ttsSpeaking = true;
      const overviews: DishOverview[] = [];
      for (let i: number = 0; i < this.dishes.length; i++) {
        const d = this.dishes[i];
        const item: DishOverview = {
          name: d.name,
          reason: d.reason,
          cost: d.cost,
          time: d.time,
        };
        overviews.push(item);
      }
      // 播报前二次检查世代，防止 await 期间被新请求覆盖
      if (generation !== this.ttsGeneration) {
        this.ttsSpeaking = false;
        return;
      }
      await this.recommendSpeaker.speakRecommendations(
        overviews,
        this.categories[this.category] || '家常清淡'
      );
    } catch (_) {
      Logger.error('语音播报失败');
    } finally {
      // 只在仍然是自己世代时才清零，避免覆盖后续世代的 ttsSpeaking
      if (generation === this.ttsGeneration) {
        this.ttsSpeaking = false;
      }
    }
  }

  /**
   * 手动切换语音播报（点击喇叭图标）
   */
  async toggleTts(): Promise<void> {
    if (this.ttsSpeaking) {
      // 正在播报则停止
      await this.recommendSpeaker.stop();
      this.ttsSpeaking = false;
    } else {
      // 未播报则开始 — 手动触发时也递增世代，确保与最新一次播报对应
      this.ttsGeneration++;
      await this.speakRecommendations(this.ttsGeneration);
    }
  }

  /**
   * 页面销毁时释放 TTS 资源
   */
  aboutToDisappear(): void {
    this.recommendSpeaker.release();
  }

  /**
   * 调用推荐管道获取结果（云端重排成功即用 AI 结果，任一步失败自动降级本地引擎）
   */
  async fetchAIRecommendations(priority?: string, resetOffset: boolean = false): Promise<void> {
    this.isLoading = true;
    this.animTrigger = false;
    // 重置"决策过程可视化"状态：每次重新推荐都从第 ① 步开始
    this.stageCode = 1;
    this.stageFailed = false;
    this.stageDetail = '正在本地筛选符合忌口与预算的候选…';
    this.aiStreamText = '';
    this.aiEvents = [];
    this.toolTraces = [];
    this.toolsDegraded = false;
    this.showRawStream = false;
    this.exTotal = 0;
    this.exPool = 0;
    this.exCand = 0;
    this.exPassed = 0;
    this.exMs = 0;
    this.exLocal = false;
    this.exFail = '';
    this.showExplain = false;
    this.aiStreamChars = 0;
    // 复位"内置兜底"标记：它只应在"本轮真的走了硬编码兜底"时为 true。
    // 不复位的话，本页一旦出现过一次兜底，之后每次成功推荐都会在 saveCurrentDecision
    // 首行被跳过，真实决策永远不落库。
    this.isHardcodedFallback = false;
    if (priority) {
      this.priorityActive = priority;
    }

    // 递增播报世代 + 强制停止当前语音播报（无论 ttsSpeaking 状态，防止竞态条件）
    this.ttsGeneration++;
    try {
      await this.recommendSpeaker.stop();
    } catch (_) { /* 忽略 stop 异常 */ }
    this.ttsSpeaking = false;

    // 重置偏移量 — 仅切换优先级时重置（确保全新推荐），换一批时保留偏移实现轮换
    if (resetOffset) {
      RecommendService.refreshOffsetMap[this.priorityActive] = 0;
    }

    try {
      const result = await RecommendService.getRecommendations(
        this.getUIContext().getHostContext() as common.Context, this.category, this.time, this.budget, this.diet,
        this.ingredients, this.hasNoIngredients, this.priorityActive, this.userNote,
        (stage: RecommendStage, detail: string): void => {
          this.onStageChange(stage, detail);
        },
        (delta: string): void => {
          this.onAiToken(delta);
        }
      );

      this.isLocalRecommend = result.isLocal;
      this.applyExplain(result.explain);

      // 进入本地推荐模式时弹窗告知用户具体原因。
      // 每个会话只弹一次：未配置 Key 是默认状态，若每次进页面、每次"换一批"都弹模态框，
      // 推荐结果会被反复挡在后面（页内已有"本地推荐模式"提示条）。
      if (this.isLocalRecommend && CloudAiService.shouldNotifyDegrade()) {
        this.showLocalFallbackDialog(result.failReason || 'AI 推荐服务暂不可用');
      }

      // 转换为 Dish 对象
      this.dishes = result.dishes.map(ai => Dish.fromAiDish(ai));
      this.runToolTraces();
      this.loadPreferenceSummary();
      this.relaxedNote = '';
      this.refreshConflictHint();

      // 入场动画
      this.getUIContext().animateTo({ duration: 600, curve: Curve.Smooth }, () => {
        this.animTrigger = true;
      });
    } catch (error) {
      // 兜底：降级到本地推荐引擎（尊重用户的所有选择条件）
      this.isLocalRecommend = true;
      const errMsg = error instanceof Error ? error.message : JSON.stringify(error);
      Logger.error('AI 推荐失败，降级本地推荐' + errMsg);
      try {
        const result = RecommendService.getLocalRecommendations(
          this.category, this.time, this.budget, this.diet, this.ingredients, this.hasNoIngredients, this.priorityActive
        );
        this.dishes = result.map(ai => Dish.fromAiDish(ai));
        this.runToolTraces();
        this.loadPreferenceSummary();
        this.applyExplain(undefined);
        this.exLocal = true;
        this.exFail = '云端与本地推荐均异常，已使用内置兜底数据';
        this.refreshConflictHint();
      } catch (_) {
        // 极端情况下的硬编码兜底
        this.dishes = [
          new Dish('番茄炒蛋', '🍅', '15分钟', '8元', '⭐', true, '15分钟', '25分钟', 8, 18,
            '经典家常菜，简单快手，人人都爱'),
          new Dish('清炒时蔬', '🥬', '10分钟', '5元', '⭐', false, '10分钟', '20分钟', 5, 15,
            '健康清爽，营养丰富'),
          new Dish('蛋炒饭', '🍚', '15分钟', '6元', '⭐', true, '15分钟', '20分钟', 6, 16,
            '剩饭变身，方便又美味')
        ];
        // 标记为演示兜底数据：不得当作真实决策写入历史，否则会污染仪表盘统计
        this.isHardcodedFallback = true;
      }
      // 仅当「本地推荐也抛异常、被迫使用内置兜底菜」时才提示。
      // 不能无条件弹：最常见的降级是 AI 挂掉但本地引擎正常返回 499 道菜里的合规推荐，
      // 此时若弹「已使用内置基础菜品兜底」，与事实不符且会误导用户对结果的信任。
      if (this.isHardcodedFallback) {
        this.showLocalFallbackDialog('AI 服务与本地推荐均出现异常，已使用内置基础菜品兜底');
      }
      this.getUIContext().animateTo({ duration: 600, curve: Curve.Smooth }, () => {
        this.animTrigger = true;
      });
    } finally {
      this.isLoading = false;
      // 保存本次决策记录到本地数据库
      this.saveCurrentDecision();
      // 加载各菜品的收藏状态
      this.loadFavoriteStatus();
      // 语音播报已改为**用户手动触发**（点喇叭按钮）。
      // 原因：在 finally 里自动播报意味着每次结果返回都会外放声音，
      // 包括降级与兜底路径 —— 在办公/地铁等场景属于强打扰，且用户无法预先关闭。
      // 刷新条件摘要（食材数量等可能已变化）
      this.conditionSummary = this.buildConditionSummary();
    }
  }

  /**
   * 管道阶段变化 → 更新三段进度
   *
   * 注意：FALLBACK 不改 stageCode，只把当前步骤标记为"失败"。
   * 否则界面会在降级时把三个步骤全画成 ✅，等于对用户撒谎。
   */
  onStageChange(stage: RecommendStage, detail: string): void {
    if (stage === RecommendStage.FALLBACK) {
      this.stageFailed = true;
    } else {
      this.stageCode = stage + 1;
      this.stageFailed = false;
    }
    this.stageDetail = detail;
      // F1：把每个阶段变成一条人话，而不是让用户去解析 JSON
      this.pushEvent(this.stageLabel(stage) + detail);
    }

    /**
   * C5–C7：跑一遍确定性工具编排，把轨迹接到事件流里。
   *
   * 为什么不 await 在结果路径上：读冰箱与查历史都要碰数据库，
   * 用户不该为了看 3 道菜去等它们。结果先出，轨迹随后补。
   */
  /** S6：加载偏好画像摘要（失败不影响推荐，只是不显示这张卡） */
  async loadPreferenceSummary(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      this.prefSummary = await RecommendService.getPreferenceSummary(context);
    } catch (e) {
      Logger.warn('画像摘要加载失败 ' + (e instanceof Error ? e.message : JSON.stringify(e)));
    }
  }

  async runToolTraces(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const res: OrchestrationResult = await RecommendService.runToolPass(
        context, this.category, this.time, this.budget, this.diet,
        this.ingredients, this.hasNoIngredients, this.priorityActive);
      this.toolTraces = res.traces;
      this.toolsDegraded = res.degraded;
      // S5：模型提议了几条、有没有被闸门拒掉的，全部如实记下来
      this.toolModelCalls = res.modelCalls === undefined ? 0 : res.modelCalls;
      this.toolRejectNotes = res.rejectNotes === undefined ? [] : res.rejectNotes;
      if (this.toolModelCalls > 0) {
        this.pushEvent('🤖 模型自行决定调用 ' + this.toolModelCalls.toString() + ' 个工具');
      }
      for (const note of this.toolRejectNotes) {
        this.pushEvent('⛔ 提议被闸门拒绝：' + note);
      }
      for (const t of res.traces) {
        this.pushEvent((t.ok ? '⑤ ' : '⚠️ ') + t.label);
      }
      if (res.degraded) {
        this.pushEvent('⚠️ ' + res.summary);
      }
    } catch (e) {
      // 工具层整体失败也不能静默
      this.toolsDegraded = true;
      const msg: string = e instanceof Error ? e.message : JSON.stringify(e);
      Logger.error('工具编排失败：' + msg);
      this.pushEvent('⚠️ 工具编排不可用，已按本地规则给出结果');
    }
  }

  /** F1：阶段前缀（① 检索 / ② 重排 / ③ 校验 / ⚠ 降级） */
    stageLabel(stage: RecommendStage): string {
      if (stage === RecommendStage.RETRIEVE) {
        return '① ';
      }
      if (stage === RecommendStage.RERANK) {
        return '② ';
      }
      if (stage === RecommendStage.VALIDATE) {
        return '③ ';
      }
      return '⚠️ ';
    }

    /** F1：只保留最近 6 条，避免长会话把面板撑爆 */
    pushEvent(text: string): void {
      if (text.length === 0) {
        return;
      }
      const next: string[] = this.aiEvents.slice();
      next.push(text);
      this.aiEvents = next.slice(-6);
    }

    /** F6：把 explain 落到原始状态字段上（undefined 时全部清零） */
    applyExplain(explain: RecommendExplain | undefined): void {
      if (explain === undefined) {
        this.exTotal = 0;
        this.exPool = 0;
        this.exCand = 0;
        this.exPassed = 0;
        this.exMs = 0;
        this.exLocal = false;
        this.exFail = '';
        return;
      }
      this.exTotal = explain.totalDishes;
      this.exPool = explain.poolSize;
      this.exCand = explain.candidateCount;
      this.exPassed = explain.gatePassed;
      this.exMs = explain.rerankMs;
      this.exLocal = explain.isLocal;
      this.exFail = explain.failureReason;
    }

  /**
   * 流式增量 → 追加到「模型实时输出」
   * 只保留尾部 800 字：推荐理由总长有限，不需要为了一屏文字把状态撑爆。
   */
  onAiToken(delta: string): void {
    let next: string = this.aiStreamText + delta;
    if (next.length > 800) {
      next = next.substring(next.length - 800);
    }
    this.aiStreamText = next;
    this.aiStreamChars += delta.length;
  }

  /**
   * 构建条件摘要文字（只在条件变化或推荐刷新时计算一次）
   */
  buildConditionSummary(): string {
    const parts: string[] = [];
    parts.push(this.categories[this.category] || '家常清淡');

    if (this.time >= 0 && this.time < this.timeLabels.length) {
      parts.push('⏰' + this.timeLabels[this.time]);
    }

    if (this.budget >= 0 && this.budget < this.budgetLabels.length) {
      parts.push('💰' + this.budgetLabels[this.budget]);
    }

    if (this.diet.length > 0) {
      const dietTexts = this.diet
        .map(i => this.dietLabels[i] || '')
        .filter(t => t.length > 0)
        .join('、');
      if (dietTexts.length > 0) {
        parts.push('❌' + dietTexts);
      }
    }

    if (this.hasNoIngredients && this.ingredients.length === 0) {
      parts.push('🈚 没有食材');
    } else if (this.ingredients.length > 0) {
      parts.push('🥬' + this.ingredients.length + '种食材');
    }

    return parts.join(' | ');
  }

  /**
   * 保存当前决策记录到本地数据库
   */
  async saveCurrentDecision(): Promise<void> {
    // P2：同一次页面会话只写一条决策记录 — "换一批"/切换优先级是同一决策的多次刷新，不重复写库
    if (this.decisionRecordSaved) {
      return;
    }
    // 硬编码演示兜底数据不是用户的真实决策，禁止落库
    if (this.isHardcodedFallback) {
      return;
    }
    if (this.dishes.length === 0) {
      return;
    }
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      // 构建 results JSON
      const resultsData: DishResultData[] = this.dishes.map(d => dishToPayload(d));
      const record: DecisionRecord = {
        category: this.category,
        categoryName: this.categories[this.category] || '家常清淡',
        time: this.time,
        timeLabel: this.time >= 0 ? (this.timeLabels[this.time] || '') : '',
        budget: this.budget,
        budgetLabel: this.budget >= 0 ? (this.budgetLabels[this.budget] || '') : '',
        diet: this.diet,
        dietLabels: this.diet.map(i => this.dietLabels[i] || ''),
        ingredients: this.ingredients,
        hasNoIngredients: this.hasNoIngredients,
        results: JSON.stringify(resultsData),
        createdAt: '',
      };
      this.currentDecisionId = await DbService.saveDecision(context, record);
      this.decisionRecordSaved = true;
      // 新增决策后立即使偏好画像缓存失效，否则口味统计长期滞后
      RecommendService.markProfileDirty();
    } catch (error) {
      Logger.error('保存决策记录失败：' + JSON.stringify(error));
    }
  }

  /**
   * 加载各菜品的收藏状态
   */
  async loadFavoriteStatus(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const map: Record<string, boolean> = {};
      for (const dish of this.dishes) {
        const isFav = await DbService.isFavorited(context, dish.name);
        map[dish.name] = isFav;
      }
      this.favoritedMap = map;
    } catch (error) {
      Logger.error('加载收藏状态失败：' + JSON.stringify(error));
    }
  }

  /**
   * 切换收藏状态
   */
  async toggleFavorite(dish: Dish): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const isFav = this.favoritedMap[dish.name] || false;
      if (isFav) {
        await DbService.removeFavorite(context, dish.name);
        this.favoritedMap[dish.name] = false;
      } else {
        const favDish: FavoriteDish = {
          dishName: dish.name,
          dishIcon: dish.icon,
          time: dish.time,
          cost: dish.cost,
          difficulty: dish.difficulty,
          hasIngredients: dish.hasIngredients,
          cookTime: dish.cookTime,
          deliveryTime: dish.deliveryTime,
          cookCost: dish.cookCost,
          deliveryCost: dish.deliveryCost,
          reason: dish.reason,
          decisionId: this.currentDecisionId >= 0 ? this.currentDecisionId : undefined,
          createdAt: '',
        };
        const id = await DbService.addFavorite(context, favDish);
        if (id > 0) {
          this.favoritedMap[dish.name] = true;
        }
      }
      // P1：收藏状态变化，失效偏好画像缓存，下次推荐立即反映本次变更
      RecommendService.markProfileDirty();
    } catch (error) {
      Logger.error('切换收藏状态失败：' + JSON.stringify(error));
    }
  }


  /**
   * AI 失败降级本地推荐时的原因提示弹窗
   */
  /**
   * C1/C2 的页面侧收口：条件把候选压得太死时，给出一句人话解释。
   * 正式的澄清交互（点选项放宽并重算）留给 C4；这里先把"为什么只有这几道"讲清楚。
   */
  /**
   * C4：用户点了某个放宽选项 —— 只改一个字段、只放宽，然后重新推荐。
   *
   * 为什么改完必须清空提示再重算：refreshConflictHint 会在新结果回来后重算，
   * 若不放宽成功（例如已经没有更宽的档位），提示会重新出现，用户不会以为"点了没反应"。
   */
  private applyConflictOption(option: ClarifyOption): void {
    if (option.key === 'budget') {
      this.budget = option.value;
    } else if (option.key === 'time') {
      this.time = option.value;
    }
    // 明确告知"已按你的选择放宽"，否则用户不确定点击是否生效
    this.relaxedNote = '已' + option.label + '，正在重新推荐';
    this.conflictHint = '';
    this.conflictOptions = [];
    this.fetchAIRecommendations(this.priorityActive, true);
  }

  private refreshConflictHint(): void {
    try {
      const analysis = RecommendService.analyzeConstraintsRaw(
        this.category, this.time, this.budget, this.diet,
        this.ingredients, this.hasNoIngredients, this.priorityActive
      );
      if (!analysis.triggered) {
        this.conflictHint = '';
        this.conflictOptions = [];
        return;
      }
      this.conflictOptions = analysis.options;
      if (analysis.options.length > 0) {
        this.conflictHint = analysis.reason + '。' + analysis.options[0].label + '，可选菜会更多。';
      } else {
        this.conflictHint = analysis.reason + '。当前已无更宽松的档位，换个口味方向试试。';
      }
    } catch (e) {
      // 提示失败不能影响推荐结果本身
      this.conflictHint = '';
      this.conflictOptions = [];
      Logger.error('约束冲突分析失败：' + (e instanceof Error ? e.message : JSON.stringify(e)));
    }
  }

  async showLocalFallbackDialog(reason: string): Promise<void> {
    try {
      await this.getUIContext().getPromptAction().showDialog({
        title: '已切换本地推荐模式',
        message: 'AI 推荐未能成功：' + reason +
          '\n\n已自动切换至本地推荐模式，从内置菜品库中为你匹配推荐，请放心使用。',
        buttons: [
          {
            text: '知道了',
            color: $r('app.color.app_primary')
          }
        ]
      });
    } catch (error) {
      Logger.error('本地模式提示弹窗失败：' + JSON.stringify(error));
    }
  }

  /**
   * 自己做花费显示（无有效价格时显示 -）
   */
  formatCookCost(cost: number): string {
    return cost > 0 ? '¥' + cost : '-';
  }

  /**
   * 外卖花费显示（无有效价格时显示 -）
   */
  formatDeliveryCost(cost: number): string {
    return cost > 0 ? '约 ¥' + cost : '-';
  }


  build() {
    Column() {
      // 顶部
      if (!this.showDetail) {
      Row() {
        this.stepDot(true)
        this.stepLine(true)
        this.stepDot(true)
        this.stepLine(true)
        this.stepDot(true)
      }
      .width('60%')
      .margin({ top: 40, bottom: 8 })
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)

      // 标题行（U5b：左返回 + 中标题居中 + 右语音按钮，左右等宽保证标题不偏）
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
          .width(72)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

        Column() {
          Text('AI 为你精选推荐')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        if (!this.isLoading && this.dishes.length > 0) {
          Text(this.ttsSpeaking ? '🔊' : '🔈')
            .fontSize(24)
            .width(72)
            .textAlign(TextAlign.End)
            .onClick(async () => {
              await this.toggleTts();
            })
        } else {
          Text('  ')
            .fontSize(15)
            .width(72)
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      // 条件回显
      Text(this.conditionSummary)
        .fontSize(13)
        .fontColor($r('app.color.text_light'))
        .margin({ bottom: 20 })
        .textAlign(TextAlign.Center)
        .padding({ left: 16, right: 16 })
      }

      // U3：详情视图（默认收起）。点摘要行进入，有返回，内容全在这里
      if (this.showDetail) {
        Scroll() {
          Column() {
            // 详情视图顶部栏（顶部留 40vp 避开状态栏）
            Row() {
              Text('‹ 返回')
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .width(64)
                .textAlign(TextAlign.Start)
                .onClick(() => {
                  this.showDetail = false;
                })
              Column() {
                Text('决策详情')
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Center)
              Text('  ')
                .fontSize(15)
                .width(64)
            }
            .width('100%')
            .margin({ top: 40, bottom: 8 })
            .padding({ left: 12, right: 12 })
            .alignItems(VerticalAlign.Center)
      // ===== 补充说明输入（喂给云端重排的软信息）=====
      if (!this.isLoading && this.dishes.length > 0) {
        Column() {
          Row() {
            Text('💬')
              .fontSize(14)
              .margin({ right: 6 })
            Text('补充说明（帮你推荐得更准）')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            // U3d：详情视图固定展开，点击不再切换
            if (!this.showDetail) {
              this.noteExpanded = !this.noteExpanded;
            }
          })

          if (this.noteExpanded || this.showDetail) {
            Row() {
            TextInput({
              placeholder: '如：两个人吃，冰箱里还有鸡蛋和番茄，今天不太想动手',
              text: this.userNote
            })
              .layoutWeight(1)
              .height(42)
              .fontSize(13)
              .backgroundColor($r('app.color.surface_subtle'))
              .borderRadius(10)
              .maxLength(60)
              .onChange((value: string) => {
                this.userNote = value;
              })

            // U10：应用按钮与输入框同一行；说明文字下移独占一行（原先三者挤在一起）
            Button() {
              Text('应用')
                .fontSize(12)
                .fontColor(Color.White)
                .maxLines(1)
            }
            .width(64)
            .height(42)
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(12)
            .margin({ left: 8 })
            .onClick(() => {
              // 重新走一遍推荐，让新描述参与重排
              this.fetchAIRecommendations(undefined, false);
            })
            }
            .width('100%')
            .margin({ top: 8 })
            .alignItems(VerticalAlign.Center)

            Text('这段描述会随候选菜品一起交给 AI，用于生成更贴合你处境的理由')
              .fontSize(11)
              .fontColor($r('app.color.text_light'))
              .lineHeight(15)
              .width('100%')
              .margin({ top: 6 })
              .padding({ left: 4 })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(12)
        .margin({ bottom: 12 })
      }

      // 本地推荐提示条（降级模式时显示）
      if (this.isLocalRecommend) {
        Row() {
          Row() {
            Text('📍')
              .fontSize(16)
              .margin({ right: 8 })
            Column() {
              Text('本地推荐模式')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#8B6914')
              Text('AI 服务暂不可用，已切换至本地匹配')
                .fontSize(11)
                .fontColor('#B8860B')
                .margin({ top: 1 })
            }
            .alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1)

          Text('本地库·' + LOCAL_DISHES.length + '道')
            .fontSize(10)
            .fontColor('#DAA520')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .backgroundColor('rgba(218,165,32,0.15)')
            .borderRadius(10)
        }
        .width('100%')
        .padding({ top: 10, bottom: 10, left: 16, right: 16 })
        .backgroundColor('rgba(255,193,7,0.10)')
        .borderRadius(12)
        .border({ width: 1, color: 'rgba(218,165,32,0.35)' })
        .margin({ bottom: 16 })
        .padding({ left: 16, right: 16 })
      }

      // 放宽确认（C4）
      if (this.relaxedNote.length > 0) {
        Row() {
          Text('✅')
            .fontSize(14)
            .margin({ right: 6 })
          Text(this.relaxedNote)
            .fontSize(12)
            .fontColor('#2E7D32')
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 8, bottom: 8, left: 16, right: 16 })
        .backgroundColor('rgba(76,175,80,0.10)')
        .borderRadius(12)
        .margin({ bottom: 10 })
      }

      // 条件过紧提示条（C1/C2）+ 可点的放宽选项（C4）
      if (this.conflictHint.length > 0) {
        Column() {
          Row() {
            Text('🧭')
              .fontSize(15)
              .margin({ right: 8 })
            Text(this.conflictHint)
              .fontSize(12)
              .fontColor('#1F5C99')
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          if (this.conflictOptions.length > 0) {
            Row() {
              ForEach(this.conflictOptions, (option: ClarifyOption) => {
                Text(option.label)
                  .fontSize(12)
                  .fontColor('#1F5C99')
                  .fontWeight(FontWeight.Medium)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(Color.White)
                  .borderRadius(14)
                  .border({ width: 1, color: 'rgba(33,150,243,0.45)' })
                  .margin({ right: 8 })
                  .onClick(() => {
                    this.applyConflictOption(option);
                  })
              }, (option: ClarifyOption) => option.id)
            }
            .width('100%')
            .margin({ top: 8 })
          }
        }
        .width('100%')
        .padding({ top: 10, bottom: 10, left: 16, right: 16 })
        .backgroundColor('rgba(33,150,243,0.08)')
        .borderRadius(12)
        .border({ width: 1, color: 'rgba(33,150,243,0.25)' })
        .margin({ bottom: 12 })
      }
      // ===== S6：偏好画像（越用越准，而且要看得见）=====
      if (!this.isLoading && this.prefSummary !== null) {
        Column() {
          Row() {
            Text('🧠 已从你的 ' + this.prefSummary.learned.toString() + ' 次决策中学习')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text(this.prefSummary.hasSignal ? '已生效' : '样本还少')
              .fontSize(9)
              .fontColor(this.prefSummary.hasSignal ? '#2E7D32' : $r('app.color.text_light'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.prefSummary.hasSignal ? 'rgba(76,175,80,0.12)' : 'rgba(107,114,128,0.10)')
              .borderRadius(8)
          }
          .width('100%')
          .margin({ bottom: 6 })

          ForEach(this.prefSummary.lines, (line: string) => {
            Row() {
              Text('·')
                .fontSize(11)
                .fontColor($r('app.color.text_light'))
                .width(10)
              Text(line)
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .layoutWeight(1)
            }
            .width('100%')
            .margin({ bottom: 3 })
          }, (line: string) => line)

          if (this.prefSummary.costText.length > 0) {
            Text(this.prefSummary.costText)
              .fontSize(10)
              .fontColor($r('app.color.text_light'))
              .margin({ top: 4 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(12)
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(12)
        .margin({ bottom: 12 })
      }
      // ===== C7：工具调用轨迹 =====
      if (!this.isLoading && this.toolTraces.length > 0) {
        Column() {
          Row() {
            Text('🧰 工具调用')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Blank()
            // S5：把"谁决定调的"摆在最显眼处——纯计划与模型决策是两种不同的东西
            Text(this.toolModelCalls > 0 ? ('模型提议 ' + this.toolModelCalls.toString()) : '代码计划')
              .fontSize(9)
              .fontColor(this.toolModelCalls > 0 ? '#5B2C6F' : $r('app.color.text_light'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.toolModelCalls > 0 ? 'rgba(142,68,173,0.12)' : 'rgba(107,114,128,0.10)')
              .borderRadius(8)
              .margin({ right: 6 })
            Text(this.toolsDegraded ? '部分降级' : '全部成功')
              .fontSize(10)
              .fontColor(this.toolsDegraded ? '#B8860B' : '#2E7D32')
          }
          .width('100%')
          .margin({ bottom: 6 })

          ForEach(this.toolTraces, (t: ToolTrace) => {
            Row() {
              Text(t.ok ? '✓' : '✕')
                .fontSize(11)
                .fontColor(t.ok ? '#2E7D32' : '#B8860B')
                .width(14)
              Text(t.by === 'model' ? '🤖' : '·')
                .fontSize(9)
                .width(12)
              Text(t.tool)
                .fontSize(10)
                .fontColor($r('app.color.text_light'))
                .width(88)
              Text(t.label)
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .layoutWeight(1)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ right: 6 })
              // U9：耗时列固定宽度右对齐——原先文案换行后 0ms 会被挤到第二行、与左侧错位
              Text(t.ms.toString() + 'ms')
                .fontSize(9)
                .fontColor($r('app.color.text_light'))
                .width(40)
                .textAlign(TextAlign.End)
            }
            .width('100%')
            .margin({ bottom: 4 })
          }, (t: ToolTrace) => t.tool + t.ms.toString())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(12)
        .margin({ bottom: 12 })
      }

      // ===== F6：为什么是这 3 道（漏斗，与复现台同口径） =====
      if (!this.isLoading && this.dishes.length > 0 && this.exTotal > 0) {
        Column() {
          Row() {
            Text('🔍 为什么是这 ' + this.dishes.length + ' 道')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text('')
          }
          .width('100%')
          .onClick(() => {
            // U3d：详情视图固定展开，点击不再切换
            if (!this.showDetail) {
              this.showExplain = !this.showExplain;
            }
          })

          if (this.showExplain || this.showDetail) {
            Column() {
              Text('菜品库 ' + this.exTotal + ' 道')
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .margin({ top: 8 })
              Text('↓ 忌口 + 预算硬过滤后 ' + this.exPool + ' 道')
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .margin({ top: 4 })
              Text('↓ 送进模型的候选 ' + this.exCand + ' 道')
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .margin({ top: 4 })
              Text('↓ 通过校验并展示 ' + this.exPassed + ' 道')
                .fontSize(11)
                .fontColor($r('app.color.app_primary'))
                .margin({ top: 4 })

              Text(this.exLocal
                ? '本次由本地引擎完成（未调用模型），耗时 ' + this.exMs + 'ms'
                : '云端重排耗时 ' + this.exMs + 'ms；时间/成本/食材均取自本地数据，未由模型生成')
                .fontSize(10)
                .fontColor($r('app.color.text_light'))
                .margin({ top: 8 })

              if (this.exFail.length > 0) {
                Text('降级原因：' + this.exFail)
                  .fontSize(10)
                  .fontColor('#B8860B')
                  .margin({ top: 6 })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(12)
        .margin({ bottom: 12 })
      }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }


      // U3：默认视图 —— 先给一行摘要入口，其余空间全部留给菜品
      if (!this.showDetail) {
        if (!this.isLoading && this.dishes.length > 0) {
          Row() {
            Text('🧭')
              .fontSize(14)
            Text('决策详情')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.app_primary'))
              .margin({ left: 6 })
            Text(this.detailSummary())
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
              .margin({ left: 6 })
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('›')
              .fontSize(16)
              .fontColor($r('app.color.text_disabled'))
          }
          .width('calc(100% - 32vp)')
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .margin({ left: 16, right: 16, bottom: 12 })
          .backgroundColor($r('app.color.card_bg'))
          .borderRadius(12)
          .onClick(() => {
            this.showDetail = true;
            // U3d：详情视图不需要用户再点一次「展开」，进入即全部展开
            this.noteExpanded = true;
            this.showExplain = true;
          })
        }
      // ===== 推荐优先级切换按钮 =====
      if (!this.isLoading && this.dishes.length > 0) {
        Row() {
          // 以时间和预算为准
          Row() {
            Text('⏰💰')
              .fontSize(14)
              .margin({ right: 4 })
            Text('时间和预算优先')
              .fontSize(12)
              .fontWeight(this.priorityActive === 'time_budget' ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.priorityActive === 'time_budget' ? Color.White : $r('app.color.app_primary'))
          }
          .padding({ top: 5, bottom: 5, left: 12, right: 12 })
          .backgroundColor(this.priorityActive === 'time_budget' ? $r('app.color.app_primary') : 'rgba(255,107,53,0.08)')
          .borderRadius(16)
          .margin({ right: 8 })
          .onClick(() => {
            if (this.priorityActive !== 'time_budget') {
              this.fetchAIRecommendations('time_budget', true);
            }
          })

          // 以食材为准
          Row() {
            Text('🥬')
              .fontSize(14)
              .margin({ right: 4 })
            Text('食材优先')
              .fontSize(12)
              .fontWeight(this.priorityActive === 'ingredients' ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.priorityActive === 'ingredients' ? Color.White : $r('app.color.app_primary'))
          }
          .padding({ top: 5, bottom: 5, left: 12, right: 12 })
          .backgroundColor(this.priorityActive === 'ingredients' ? $r('app.color.app_primary') : 'rgba(255,107,53,0.08)')
          .borderRadius(16)
          .margin({ right: 8 })
          .onClick(() => {
            if (this.priorityActive !== 'ingredients') {
              this.fetchAIRecommendations('ingredients', true);
            }
          })

          // 平衡推荐（默认）
          Row() {
            Text('⚖️')
              .fontSize(14)
              .margin({ right: 4 })
            Text('综合推荐')
              .fontSize(12)
              .fontWeight(this.priorityActive === 'balanced' ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.priorityActive === 'balanced' ? Color.White : $r('app.color.app_primary'))
          }
          .padding({ top: 5, bottom: 5, left: 12, right: 12 })
          .backgroundColor(this.priorityActive === 'balanced' ? $r('app.color.app_primary') : 'rgba(255,107,53,0.08)')
          .borderRadius(16)
          .onClick(() => {
            if (this.priorityActive !== 'balanced') {
              this.fetchAIRecommendations('balanced', true);
            }
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 12 })
      }

      // 加载中状态：三段式「决策过程」可视化（替代原来的单个菊花灯）
      if (this.isLoading) {
        Column() {
          Column() {
            Row() {
              Text('AI 决策过程')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))

              Blank()

              if (!this.stageFailed && this.stageCode > 0) {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color($r('app.color.app_primary'))
              }
            }
            .width('100%')
            .margin({ bottom: 8 })
            .alignItems(VerticalAlign.Center)

            this.stageItem(1, '本地检索', '忌口 / 预算硬过滤 + 多维加权打分')
            this.stageItem(2, '云端重排', '只在候选集合内排序，从架构上杜绝幻觉')
            this.stageItem(3, '结构校验', '白名单 + 二次忌口 + 数值回填本地')
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 14, bottom: 14 })
          .backgroundColor($r('app.color.card_bg'))
          .borderRadius(14)

          // 当前阶段的一句话说明
          if (this.stageDetail.length > 0) {
            Text(this.stageDetail)
              .fontSize(12)
              .fontColor(this.stageFailed ? '#B8860B' : $r('app.color.text_secondary'))
              .margin({ top: 10 })
              .width('100%')
              .textAlign(TextAlign.Center)
          }

                    // F1：人话事件流（替代把模型原始 JSON 直接糊在屏幕上）
          if (this.aiEvents.length > 0) {
            Column() {
              ForEach(this.aiEvents, (line: string, idx: number) => {
                Row() {
                  Text(line)
                    .fontSize(11)
                    .fontColor(idx === this.aiEvents.length - 1 ? $r('app.color.app_primary') : '#5B6470')
                    .lineHeight(16)
                    .layoutWeight(1)
                }
                .width('100%')
                .margin({ bottom: 4 })
              }, (line: string, idx: number) => idx.toString() + line)

              // 原始返回默认折叠：需要核对时能展开，不需要时它不该占屏幕
              if (this.aiStreamText.length > 0) {
                Text(this.showRawStream ? '收起模型原始输出' : '查看模型原始输出（' + this.aiStreamChars + ' 字）')
                  .fontSize(10)
                  .fontColor($r('app.color.text_light'))
                  .margin({ top: 4 })
                  .onClick(() => {
                    this.showRawStream = !this.showRawStream;
                  })
                if (this.showRawStream) {
                  Scroll() {
                    Text(this.aiStreamText + '▍')
                      .fontSize(10)
                      .fontColor('#5B6470')
                      .lineHeight(15)
                      .width('100%')
                  }
                  .height(110)
                  .width('100%')
                  .margin({ top: 6 })
                  .scrollBar(BarState.Off)
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .margin({ top: 10 })
            .backgroundColor($r('app.color.surface_alt'))
            .borderRadius(12)
          }
        }
        .width('100%')
        .height('60%')
        .padding({ left: 20, right: 20 })
        .justifyContent(FlexAlign.Center)
      } else {
        // F2：候选不足空态。原先 dishes 为空时这一块什么都不渲染，
        // 用户看到的是"白屏" —— 会以为 App 坏了，而不是"条件太严"。
        if (!this.isLoading && this.dishes.length === 0) {
          Column() {
            Text('🍽️')
              .fontSize(56)
              .margin({ bottom: 12 })
            Text('这次没筛出合适的菜')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .margin({ bottom: 6 })
            Text('条件可能太严了。可以放宽预算或换个口味方向再试一次')
              .fontSize(13)
              .fontColor($r('app.color.text_light'))
              .textAlign(TextAlign.Center)
              .margin({ bottom: 18 })

            Row() {
              Button() {
                Text('换个口味方向')
                  .fontSize(14)
                  .fontColor($r('app.color.app_primary'))
              }
              .height(44)
              .padding({ left: 18, right: 18 })
              .backgroundColor($r('app.color.card_bg'))
              .borderRadius(22)
              .border({ width: 1, color: $r('app.color.app_primary') })
              .onClick(() => {
                this.category = (this.category + 1) % this.categories.length;
                this.fetchAIRecommendations(this.priorityActive, true);
              })

              Button() {
                Text('返回第一问')
                  .fontSize(14)
                  .fontColor(Color.White)
              }
              .height(44)
              .padding({ left: 18, right: 18 })
              .backgroundColor($r('app.color.app_primary'))
              .borderRadius(22)
              .margin({ left: 10 })
              .onClick(() => {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
              })
            }
          }
          .width('100%')
          .height('60%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 32, right: 32 })
        }

        // 菜品推荐列表
        Scroll() {
          Column() {
            ForEach(this.dishes, (dish: Dish, index: number) => {
              this.dishCard(dish, index)
            }, (item: Dish) => item.name)
          }
          .width('100%')
          .padding({ left: 20, right: 20 })
        }
        .edgeEffect(EdgeEffect.Spring)
        .height('60%')

        // 底部按钮
        Button() {
          Row() {
            Text('换一批')
              .fontSize(16)
              .fontColor($r('app.color.app_primary'))
            Text('↻')
              .fontSize(18)
              .fontColor($r('app.color.app_primary'))
              .margin({ left: 6 })
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('50%')
        .height(44)
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(22)
        .border({ width: 1.5, color: $r('app.color.app_primary') })
        .margin({ bottom: 16 })
        .onClick(() => {
          // 先偏移，再刷新 — 确保换一批时拿到不同的菜
          RecommendService.refreshOffsetMap[this.priorityActive] += 3;
          this.fetchAIRecommendations(undefined, false);
        })

        Button() {
          Text('重新选择条件')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
        }
        .backgroundColor(Color.Transparent)
        .margin({ bottom: 8 })
        .onClick(() => {
          this.getUIContext().getRouter().back();
        })
        .enabled(!this.isLoading)

        Button() {
          Text('🔄 重新开始')
            .fontSize(12)
            .fontColor($r('app.color.text_light'))
        }
        .backgroundColor(Color.Transparent)
        .margin({ bottom: 56 })
        .onClick(() => {
          this.getUIContext().getRouter().clear();
          this.getUIContext().getRouter().pushUrl({ url: 'pages/Index' });
        })
        .enabled(!this.isLoading)
      }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  /**
   * 单个阶段行：已完成 ✅ / 进行中 ⏳ / 未开始 ○ / 此处降级 ⚠️
   */
  @Builder
  stageItem(step: number, title: string, desc: string) {
    Row() {
      Text(this.stageIcon(step))
        .fontSize(15)
        .width(24)

      Column() {
        Text(title)
          .fontSize(13)
          .fontWeight(this.stageCode === step && !this.stageFailed ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.stageCode > step ? $r('app.color.text_secondary') : $r('app.color.text_primary'))

        Text(desc)
          .fontSize(10)
          .fontColor($r('app.color.text_light'))
          .margin({ top: 1 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 5, bottom: 5 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.stageCode >= step ? 1 : 0.45)
  }

  /** 阶段图标：⚠️ 只出现在真正降级的那一步 */
  stageIcon(step: number): string {
    if (this.stageFailed && this.stageCode === step) {
      return '⚠️';
    }
    if (this.stageCode > step) {
      return '✅';
    }
    if (this.stageCode === step) {
      return '⏳';
    }
    return '○';
  }

  @Builder
  dishCard(dish: Dish, index: number) {
    Column() {
      // 菜品头部：图标 + 名称 + 难度 + 收藏按钮
      Row() {
        Text(dish.icon)
          .fontSize(32)
          .margin({ right: 12 })

        Column() {
          Text(dish.name)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))

          // AI推荐理由
          if (dish.reason.length > 0) {
            Text('💡 ' + dish.reason)
              .fontSize(12)
              .fontColor($r('app.color.state_warning'))
              .margin({ top: 2 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }

          Text(dish.metaText)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // 收藏按钮
        Text(this.favoritedMap[dish.name] ? '❤️' : '🤍')
          .fontSize(24)
          .margin({ left: 8 })
          .onClick(() => {
            this.toggleFavorite(dish);
          })
      }
      .width('100%')
      .margin({ bottom: 8 })

      // 食材状态提示（当 hasNoIngredients=true 时，所有菜品都视为缺食材）
      if (this.hasNoIngredients) {
        // 用户没有任何食材 — 无论 AI/本地返回什么，都显示"需要购买食材"
        Text('🛒 需要购买食材（家里暂无食材）')
          .fontSize(12)
          .fontColor($r('app.color.text_light'))
          .margin({ bottom: 4 })
      } else if (dish.hasIngredients) {
        Text('✅ 家中常备食材，可以直接做')
          .fontSize(12)
          .fontColor($r('app.color.state_success'))
          .margin({ bottom: 4 })
      } else {
        Text('🛒 需要购买食材')
          .fontSize(12)
          .fontColor($r('app.color.text_light'))
          .margin({ bottom: 4 })
      }

      // 自己做 vs 外卖对比
      Row() {
        // 自己做
        Column() {
          Text('👨‍🍳 自己做')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))

          Text(dish.cookTime)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })

          Text(this.formatCookCost(dish.cookCost))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.state_success'))
            .margin({ top: 2 })

            // D7：成本来源角标（用户回填过就显示"来自你的 N 次记录"）
            Text(dish.cookCostFromUser ? ('来自你的 ' + dish.userSamples.toString() + ' 次记录') : '估算值')
              .fontSize(9)
              .fontColor(dish.cookCostFromUser ? '#2E7D32' : $r('app.color.text_light'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(dish.cookCostFromUser ? 'rgba(76,175,80,0.12)' : 'rgba(107,114,128,0.10)')
              .borderRadius(8)
              .margin({ top: 3 })

          Button() {
            Text('看教程')
              .fontSize(12)
              .fontColor(Color.White)
          }
          .width(80)
          .height(28)
          .backgroundColor($r('app.color.state_success'))
          .borderRadius(14)
          .margin({ top: 8 })
          .onClick(async () => {
            await this.openTutorial(dish);
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .padding(10)

        // VS
        Text('VS')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_light'))

        // 点外卖
        Column() {
          Text('🛵 点外卖')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))

          Text(dish.deliveryTime)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })

          Text(this.formatDeliveryCost(dish.deliveryCost))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.app_primary'))
            .margin({ top: 2 })

          Button() {
            Text('点外卖')
              .fontSize(12)
              .fontColor(Color.White)
          }
          .width(80)
          .height(28)
          .backgroundColor($r('app.color.app_primary'))
          .borderRadius(14)
          .margin({ top: 8 })
          .onClick(async () => {
            await this.openDelivery(dish);
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .padding(10)
      }
      .width('100%')
      .padding({ top: 12 })
      .alignItems(VerticalAlign.Center)
      // 需要购买食材时显示"一键导出购物清单"按钮
      if (!dish.hasIngredients || this.hasNoIngredients) {
        Button() {
          Row() {
            Text('🛒')
              .fontSize(16)
              .margin({ right: 6 })
            Text('一键导出购物清单')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
          }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .height(44)
        .backgroundColor($r('app.color.app_primary'))
        .borderRadius(20)
        .shadow({ radius: 6, color: 'rgba(255,107,53,0.30)', offsetY: 3 })
        .margin({ top: 12 })
        .onClick(() => {
          this.navigateToShoppingListForDish(dish);
        })
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(16)
    .padding(16)
    .shadow({ radius: 6, color: 'rgba(0,0,0,0.06)', offsetY: 3 })
    .margin({ bottom: 16 })
    .opacity(this.animTrigger ? 1 : 0)
    .translate({ y: this.animTrigger ? 0 : 40 + Math.min(index, 5) * 20 })
    .animation({ duration: 400, curve: Curve.Smooth })
  }

  @Builder
  stepDot(active: boolean) {
    Circle()
      .width(10)
      .height(10)
      .fill(active ? $r('app.color.app_primary') : $r('app.color.step_inactive'))
  }

  @Builder
  stepLine(active: boolean) {
    Line()
      .width(40)
      .height(2)
      .stroke(active ? $r('app.color.app_primary') : $r('app.color.step_inactive'))
      .strokeWidth(2)
      .margin({ left: 6, right: 6 })
  }

  /** U3：摘要行文字，过长由 UI 省略 */
  detailSummary(): string {
    const parts: string[] = [];
    if (this.toolTraces.length > 0) {
      parts.push(this.toolTraces.length + ' 步工具调用');
    }
    if (this.prefSummary !== null) {
      parts.push('已学习 ' + this.prefSummary.learned + ' 次决策');
    }
    if (this.userNote.length > 0) {
      parts.push('含补充说明');
    }
    return parts.length === 0 ? '' : '· ' + parts.join(' · ');
  }

  // 导航到菜品详情页
  openTutorial(dish: Dish): void {
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/DishDetail',
        params: {
          name: dish.name,
          icon: dish.icon,
          reason: dish.reason,
          difficulty: dish.difficulty,
          time: dish.time,
          cost: dish.cost,
          requiredIngredients: JSON.stringify(dish.requiredIngredients),
        }
      });
    } catch (error) {
      Logger.error('Recommend: 打开菜品详情失败 ' + JSON.stringify(error));
    }
  }

  /**
   * "点外卖" — 一次外部交接，不是下单
   *
   * 懂吃不替用户下单（外卖平台没有公开可申请的搜索接口，硬编深链在未安装时
   * 会静默失败），但也不该用一句"暂未开发"把刚做完决策的用户拦在最后一米。
   * 这里做的是真实可用的交接：复制"菜名 + 外卖"，并尝试打开该词的搜索结果；
   * 两步都失败时，提示会明确告诉用户手动记下什么。
   */
  async openDelivery(dish: Dish): Promise<void> {
    const ui = this.getUIContext();
    const result = await ExternalLinkService.handoff(ui, dish.name + ' 外卖');
    ExternalLinkService.toastHandoff(ui, result);
  }

  /**
   * 导航到购物清单页面（针对单个菜品）
   */
  navigateToShoppingListForDish(dish: Dish): void {
    const navItem: DishResultData = dishToPayload(dish);
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/ShoppingList',
        params: {
          dishes: JSON.stringify([navItem]),
          hasNoIngredients: this.hasNoIngredients,
          userIngredients: JSON.stringify(this.ingredients),
        }
      });
    } catch (error) {
      Logger.error('Recommend: 打开购物清单失败 ' + JSON.stringify(error));
    }
  }
}
