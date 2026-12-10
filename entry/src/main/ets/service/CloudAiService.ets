/**
 * CloudAiService - 云端大模型服务（阿里云百炼 / 通义千问，OpenAI 兼容接口）
 *
 * 与旧实现的本质区别
 * ------------------
 * 旧实现（AiModelService）是"一次裸调用"：把用户条件丢给模型，模型直接吐出 3 道菜的 JSON。
 * 问题在于**生成式模型会违反硬约束**——推荐用户忌口的菜、超出预算的菜，
 * 也可能编造不在菜品库里的菜（幻觉），而后端只能被动接受。
 *
 * 新实现采用「检索增强 + 受约束重排」两段式：
 *   ① 本地结构化检索（确定性）：忌口一票否决 + 预算/时间过滤 + 评分排序，
 *      从 500 道菜里收敛出 10~15 个**必然合规**的候选，并携带各自的量化特征。
 *   ② 云端 LLM 重排（语义）：模型只在候选集合内排序，并结合用户自然语言化的
 *      真实处境（几个人吃、冰箱里有什么、今天累不累）给出个性化推荐理由。
 *   ③ 输出校验：解析失败/越界/幻觉菜名/超长理由 一律判为无效并重试一次。
 *   ④ 降级：仍失败则回退到「本地排序结果 + 模板理由」。
 *
 * 这样拆分的好处：**硬约束由本地保证，模型只负责它真正擅长的语义理解与解释**，
 * 既消除了幻觉风险，又让推荐理由从模板句变成有针对性的说明。
 *
 * 密钥管理
 * --------
 * API Key 绝不硬编码在业务逻辑里。优先级：
 *   1. 用户在「AI 设置」页填写的 Key（持久化在应用 Preferences）
 *   2. 首次运行时写入的默认 Key（见 DEFAULT_API_KEY，便于演示）
 * 需要彻底移除客户端密钥时，把 chat() 的请求地址换成自建服务端代理即可，
 * 其余逻辑无需改动。
 */
import { preferences } from '@kit.ArkData';
import { Logger } from './Logger';
import { common } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { RecommendConditions } from './DishTypes';
import { CandidateDish, RerankItem, RerankResult, CloudAiConfig, CloudAiTestResult, ChatMessage, ChatRequestBody, ChatResponse, StreamChatResponse, DeltaListener, RawRerankPayload, RESULT_COUNT, MAX_REASON_LEN, CONNECT_TIMEOUT_MS, READ_TIMEOUT_MS } from './AiTypes';
import { AiResponseValidator } from './AiResponseValidator';
import { AiHttpClient } from './AiHttpClient';
import { extractToolCalls, gateToolCalls, ToolCallDecision, ToolCallRequest } from './ToolCallGate';
import { ToolContext } from './ToolRegistry';
import { ApiKeyStore } from './ApiKeyStore';

// ===== 默认配置 =====
const PREF_NAME = 'cloud_ai_config';
const KEY_API_KEY = 'api_key';
const KEY_MODEL = 'model';
const KEY_ENABLED = 'enabled';
const KEY_BASE_URL = 'base_url';

/** 百炼 OpenAI 兼容接口地址 */
const DEFAULT_BASE_URL = 'https://dashscope.aliyuncs.com/compatible-mode/v1';
/**
 * 默认模型：qwen-plus。
 *
 * 为什么不是更便宜的 qwen-flash（2026-12-10 实测）：
 *   qwen-flash 返回 403 AllocationQuota.FreeTierOnly —— 新人免费额度用尽后，
 *   账号处于「仅使用免费额度」模式，会拒绝付费续用；
 *   而同一把 Key 调 qwen-plus / qwen-max 都返回 200。
 * 所以默认值改为实测可用的 qwen-plus；设置页填 qwen-flash 仍可覆写，
 * 待控制台关闭「仅使用免费额度」或充值后即可切回。
 */
const DEFAULT_MODEL = 'qwen-plus';
/**
 * 密钥来源（**源码中不出现任何明文密钥**）：
 *   1. 用户在「AI 设置」页填写 → 持久化到应用 Preferences（唯一来源，可随时更换）
 *   2. 未配置时：AI 功能关闭并提示去设置页填写，本地推荐照常工作
 *
 * 【为什么不再支持 rawfile 预置密钥】
 * rawfile 目录会被完整打包进 HAP。一旦把 Key 放进 rawfile/ai-config.local.json，
 * .gitignore 只能挡住版本库，挡不住安装包 —— 任何拿到 HAP 的人都能解包取出 Key。
 * 因此密钥只保存到应用私有的 Preferences，发布包内不携带任何凭据。
 *
 * 若需彻底不在客户端持有密钥，把 baseUrl 改为自建服务端代理地址即可，
 * 检索/重排/校验逻辑无需任何改动。
 */
/** 占位默认值：留空表示"必须由用户配置"，避免源码里出现密钥 */
const DEFAULT_API_KEY: string = '';

// ===== 超时与限制 =====

export class CloudAiService {
  private static prefs: preferences.Preferences | null = null;
  /** 本次会话内是否已提示过降级（避免每条推荐都弹窗打扰） */
  private static degradeNotified: boolean = false;

  // ==================== 配置读写 ====================

  static async init(context: common.Context): Promise<void> {
    // E1 拆分后必须在这里注入"如何取 baseUrl"：
    // HTTP 层（AiHttpClient）不再反向依赖配置层，改为接收一个 provider。
    // 放在判断 prefs 之前，保证即使提前返回过，provider 也一定被设置。
    AiHttpClient.configure((): Promise<string> => CloudAiService.getBaseUrl());
    if (CloudAiService.prefs) {
      return;
    }
    try {
      CloudAiService.prefs = await preferences.getPreferences(context, { name: PREF_NAME });

      // 密钥只可能来自用户在「AI 设置」页的输入（已持久化在 Preferences）。
      // 发布包内不携带任何预置凭据，未配置时自动走本地推荐引擎。
        // E2：把老版本写在 Preferences 里的明文 Key 迁移到系统密钥库。
        // 顺序必须是"先写密钥库、成功后再删明文" —— 先删后写，一旦密钥库失败 Key 就没了。
        const legacy: string = await CloudAiService.prefs.get(KEY_API_KEY, '') as string;
        if (legacy !== '') {
          const moved: boolean = await ApiKeyStore.save(legacy);
          if (moved) {
            await CloudAiService.prefs.delete(KEY_API_KEY);
            await CloudAiService.prefs.flush();
            Logger.info('CloudAiService: 已将明文 API Key 迁移到系统密钥库，并清除 Preferences 中的明文');
          } else {
            Logger.warn('CloudAiService: 密钥库不可用，明文 Key 暂留 Preferences（降级状态）');
          }
        }
        const saved: string = await CloudAiService.getApiKey();
      if (saved === '') {
        Logger.info('CloudAiService: 未配置 API Key，当前使用本地推荐引擎；可在「AI 设置」页填写');
      }
    } catch (error) {
      // Preferences 打不开不是致命错误：拿不到配置就等同于"未配置"，
      // 本地推荐引擎照常工作，不应让整个 App 起不来。
      CloudAiService.prefs = null;
      Logger.error('CloudAiService: 初始化配置存储失败 ' + JSON.stringify(error));
    }
  }

  static async getApiKey(): Promise<string> {
    // 顺序：系统密钥库 → Preferences（历史明文，仅降级兜底）
    const fromStore: string = await ApiKeyStore.get();
    if (fromStore !== '') {
      return fromStore;
    }
    if (!CloudAiService.prefs) {
      return DEFAULT_API_KEY;
    }
    try {
      return await CloudAiService.prefs.get(KEY_API_KEY, DEFAULT_API_KEY) as string;
    } catch (error) {
      Logger.error('CloudAiService: 读取 API Key 失败 ' + JSON.stringify(error));
      return DEFAULT_API_KEY;
    }
  }

  static async getModel(): Promise<string> {
    if (!CloudAiService.prefs) {
      return DEFAULT_MODEL;
    }
    try {
      const m = await CloudAiService.prefs.get(KEY_MODEL, DEFAULT_MODEL) as string;
      return m.trim() === '' ? DEFAULT_MODEL : m;
    } catch (error) {
      Logger.error('CloudAiService: 读取模型名失败 ' + JSON.stringify(error));
      return DEFAULT_MODEL;
    }
  }

  static async getBaseUrl(): Promise<string> {
    if (!CloudAiService.prefs) {
      return DEFAULT_BASE_URL;
    }
    try {
      const u = await CloudAiService.prefs.get(KEY_BASE_URL, DEFAULT_BASE_URL) as string;
      return u.trim() === '' ? DEFAULT_BASE_URL : u;
    } catch (error) {
      Logger.error('CloudAiService: 读取接口地址失败 ' + JSON.stringify(error));
      return DEFAULT_BASE_URL;
    }
  }

  static async isEnabled(): Promise<boolean> {
    if (!CloudAiService.prefs) {
      return true;
    }
    try {
      return (await CloudAiService.prefs.get(KEY_ENABLED, 1)) === 1;
    } catch (error) {
      Logger.error('CloudAiService: 读取开关状态失败 ' + JSON.stringify(error));
      return true;
    }
  }

  /**
   * 保存配置。
   *
   * 注意：这里**吞掉异常但不返回成功** —— 调用方（设置页）需要知道保存失败
   * 才能提示用户，所以抛出前已经写了明确日志；是否提示由页面决定。
   */
  static async saveConfig(config: CloudAiConfig): Promise<void> {
    if (!CloudAiService.prefs) {
      throw new Error('配置存储未初始化，无法保存');
    }
    try {
      const keyText: string = config.apiKey.trim();
        const stored: boolean = await ApiKeyStore.save(keyText);
        if (stored) {
          // 密钥库写入成功 → 顺手清掉历史明文，避免两处并存
          await CloudAiService.prefs.delete(KEY_API_KEY);
        } else {
          // 密钥库不可用：降级为明文，但必须显式标记并告警，不能静默
          ApiKeyStore.markPlaintextFallback();
          await CloudAiService.prefs.put(KEY_API_KEY, keyText);
          Logger.warn('CloudAiService: 系统密钥库不可用，API Key 降级为明文存储（Preferences）');
        }
      await CloudAiService.prefs.put(KEY_MODEL, config.model.trim() === '' ? DEFAULT_MODEL : config.model.trim());
      await CloudAiService.prefs.put(KEY_ENABLED, config.enabled ? 1 : 0);
      await CloudAiService.prefs.put(KEY_BASE_URL,
        config.baseUrl.trim() === '' ? DEFAULT_BASE_URL : config.baseUrl.trim());
      await CloudAiService.prefs.flush();
    } catch (error) {
      Logger.error('CloudAiService: 保存配置失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /** 是否已配置可用的 Key */
  static async isConfigured(): Promise<boolean> {
    const key = await CloudAiService.getApiKey();
    return key.trim().length > 0;
  }

  /** 读取当前配置（设置页用） */
  static async loadConfig(): Promise<CloudAiConfig> {
    return {
      apiKey: await CloudAiService.getApiKey(),
      model: await CloudAiService.getModel(),
      enabled: await CloudAiService.isEnabled(),
      baseUrl: await CloudAiService.getBaseUrl()
    } as CloudAiConfig;
  }

  /** 重置"已提示过降级"标记（用户主动重试时调用） */
  static resetDegradeNotice(): void {
    CloudAiService.degradeNotified = false;
  }

  /** 是否应该弹出降级提示（每个会话只提示一次） */
  static shouldNotifyDegrade(): boolean {
    if (CloudAiService.degradeNotified) {
      return false;
    }
    CloudAiService.degradeNotified = true;
    return true;
  }

  // ==================== 连接检测 ====================

  /**
   * 用一次极小的真实请求检测 Key 与模型是否可用
   */
  static async testConnection(apiKey: string, model: string): Promise<CloudAiTestResult> {
    const start = Date.now();
    try {
      const reply = await AiHttpClient.callChat(
        apiKey.trim(),
        model.trim() === '' ? DEFAULT_MODEL : model.trim(),
        '你是连通性测试助手，只回复 OK。',
        '回复 OK',
        8
      );
      const cost = Date.now() - start;
      return {
        ok: true,
        message: '连接成功，模型回复：' + reply.trim().substring(0, 20) + '（' + cost + 'ms）',
        latencyMs: cost
      } as CloudAiTestResult;
    } catch (err) {
      const msg = err instanceof Error ? err.message : JSON.stringify(err);
      return {
        ok: false,
        message: CloudAiService.friendlyError(msg),
        latencyMs: Date.now() - start
      } as CloudAiTestResult;
    }
  }

  /** 把底层错误翻译成用户能看懂的话 */
  private static friendlyError(msg: string): string {
    if (msg.indexOf('401') >= 0 || msg.indexOf('InvalidApiKey') >= 0 ||
      msg.indexOf('invalid_api_key') >= 0) {
      return 'API Key 无效或已失效，请重新生成后填写';
    }
    // 配额类错误必须先于泛化的 403 判断，否则用户只看到「无权访问」，不知道下一步做什么
    if (msg.indexOf('FreeTierOnly') >= 0 || msg.indexOf('Free quota exhausted') >= 0) {
      return '该模型的免费额度已用尽：请在百炼控制台关闭「仅使用免费额度」或充值后重试，'
        + '也可在设置里改用 qwen-plus';
    }
    if (msg.indexOf('AllocationQuota') >= 0) {
      return '模型额度不足：请检查百炼控制台的额度与「仅使用免费额度」开关';
    }
    if (msg.indexOf('403') >= 0) {
      return '无权访问该模型：可能是免费额度已用尽，或该模型未开通';
    }
    if (msg.indexOf('404') >= 0) {
      return '模型名不存在，请检查模型名是否拼写正确';
    }
    if (msg.indexOf('429') >= 0) {
      return '请求过于频繁，请稍后再试';
    }
    if (msg.indexOf('timeout') >= 0 || msg.indexOf('Timeout') >= 0) {
      return '请求超时，请检查网络后重试';
    }
    if (msg.indexOf('Arrearage') >= 0) {
      return '账户欠费，请检查百炼控制台';
    }
    return msg;
  }

  // ==================== 核心：候选重排 ====================

  /**
   * 让云端模型对本地筛选出的候选菜品做语义重排并生成个性化推荐理由。
   *
   * @param conditions 用户条件
   * @param candidates 本地检索层产出的合规候选
   * @param profileSummary 用户画像摘要（自然语言，含收藏与近期偏好）
   * @param userNote 用户自由补充的处境描述（可为空）
   * @param onDelta 传非空则启用流式：模型每吐一段就回调一次，UI 可实时展示
   */
  static async rerankCandidates(
    conditions: RecommendConditions,
    candidates: CandidateDish[],
    profileSummary: string,
    userNote: string = '',
    onDelta: DeltaListener | null = null
  ): Promise<RerankResult> {
    if (candidates.length === 0) {
      return { ok: false, items: [], failReason: '候选菜品为空' } as RerankResult;
    }
    const apiKey = await CloudAiService.getApiKey();
    if (apiKey.trim() === '') {
      return { ok: false, items: [], failReason: '未配置 API Key' } as RerankResult;
    }
    const model = await CloudAiService.getModel();

    const systemPrompt = CloudAiService.buildSystemPrompt();
    const userPrompt = CloudAiService.buildRerankPrompt(conditions, candidates, profileSummary, userNote);

    let lastErr = '';
    // 最多两次尝试：第一次流式（实时可见），失败后第二次改为一次性请求（更稳，
    // 也避免"流式通道本身不可用"时把整条 AI 能力判死）
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        // 第二次重试降温，降低再次跑偏的概率
        const temperature = attempt === 0 ? 0.3 : 0.1;
        const useStream: boolean = onDelta !== null && attempt === 0;
        let raw: string;
        if (useStream && onDelta !== null) {
          raw = await AiHttpClient.callChatStream(
            apiKey, model, systemPrompt, userPrompt, 900, temperature, onDelta);
        } else {
          raw = await AiHttpClient.callChat(apiKey, model, systemPrompt, userPrompt, 900, temperature);
        }
        const parsed = AiResponseValidator.parseRerank(raw);
        if (parsed === null) {
          lastErr = '返回内容不是合法 JSON';
          Logger.warn('CloudAiService: 第 ' + (attempt + 1) + ' 次解析失败');
          continue;
        }
        const validated = AiResponseValidator.validateRerank(parsed, candidates, conditions);
        if (validated.length === 0) {
          lastErr = '返回结果未通过约束校验';
          Logger.warn('CloudAiService: 第 ' + (attempt + 1) + ' 次校验失败');
          continue;
        }
        return { ok: true, items: validated, failReason: '' } as RerankResult;
      } catch (err) {
        lastErr = err instanceof Error ? err.message : JSON.stringify(err);
        // 认证类错误重试没有意义，直接返回
        if (lastErr.indexOf('401') >= 0 || lastErr.indexOf('403') >= 0) {
          break;
        }
        Logger.warn('CloudAiService: 第 ' + (attempt + 1) + ' 次调用异常：' + lastErr);
      }
    }
    return {
      ok: false,
      items: [],
      failReason: CloudAiService.friendlyError(lastErr)
    } as RerankResult;
  }

  /**
   * 让模型**自己决定**这一轮要调哪几个工具（S5）。
   *
   * 与 rerankCandidates 的关系
   * ------------------------
   * 两者是同一轮决策的两个产物：先问"你要查什么"（本方法），再问"这几道菜怎么排"（rerank）。
   * 分开调用而不是塞进一个 prompt，理由是**可判性**：
   * 工具提议只输出 3 行 JSON，闸门能逐条裁决；混进排序结果里就没法分开了。
   *
   * 失败一律返回空数组，绝不抛给调用方——没有提议时编排层走确定性计划，
   * 功能不降级，只是少了"模型自主"这一层。
   */
  static async proposeToolCalls(
    conditions: RecommendConditions,
    ingredients: string[],
    hasNoIngredients: boolean,
    candidateCount: number
  ): Promise<ToolCallDecision[]> {
    try {
      const apiKey = await CloudAiService.getApiKey();
      if (apiKey.trim() === '') {
        return [];
      }
      const model = await CloudAiService.getModel();
      const systemPrompt = CloudAiService.buildToolPlanPrompt();
      const userPrompt = CloudAiService.buildToolPlanUserPrompt(
        conditions, ingredients, hasNoIngredients, candidateCount);
      // 上限给 200 token：这条请求只需要 3 行 JSON，给多了只会让它开始解释
      const raw: string = await AiHttpClient.callChat(apiKey, model, systemPrompt, userPrompt, 200, 0.1);
      const requests: ToolCallRequest[] = extractToolCalls(raw);
      if (requests.length === 0) {
        Logger.info('CloudAiService: 模型未提议任何工具调用');
        return [];
      }
      const gateCtx: ToolContext = {
        candidates: [],
        ingredients: ingredients,
        hasNoIngredients: hasNoIngredients
      } as ToolContext;
      const decisions: ToolCallDecision[] = gateToolCalls(requests, gateCtx);
      let accepted = 0;
      for (const d of decisions) {
        if (d.accepted) {
          accepted++;
        } else {
          Logger.warn('CloudAiService: 工具提议被拒 - ' + d.tool + '：' + d.rejectReason);
        }
      }
      Logger.info('CloudAiService: 模型提议 ' + decisions.length.toString() +
        ' 个工具，通过 ' + accepted.toString() + ' 个');
      return decisions;
    } catch (err) {
      // 工具提议失败不影响主链路：编排层会退回确定性计划
      Logger.warn('CloudAiService: 工具提议失败 ' +
        (err instanceof Error ? err.message : JSON.stringify(err)));
      return [];
    }
  }

  private static buildToolPlanPrompt(): string {
    return '你是「懂吃」App 的决策助手，现在**只做一件事**：判断为了给出更贴合的建议，需要先查哪几样信息。\n\n' +
      '你可以调用的工具（工具名必须原样使用）：\n' +
      '1. dish.search —— 汇总本地已筛出的候选菜（恒有用，可省）\n' +
      '2. fridge.read —— 读取用户登记过的冰箱食材（用户说没食材时不要调用）\n' +
      '3. cost.compare —— 比较自己做与点外卖的花费（没有候选时无意义）\n' +
      '4. shopping.list —— 列出还缺哪几样食材（没有候选时无意义）\n' +
      '5. history.query —— 查最近几次决策记录（判断是不是第一次、口味是否反复）\n\n' +
      '规则：\n' +
      '- 最多选 3 个，只选**这一轮真的需要**的；不确定就不选。\n' +
      '- 工具**不接受任何参数**，不要输出 args 字段。\n' +
      '- reason 不超过 20 个字，说明为什么要查它。\n' +
      '- 只输出 JSON，不要解释、不要 markdown 代码块。\n\n' +
      '输出格式：{"tool_calls":[{"tool":"history.query","reason":"判断是不是第一次用"}]}';
  }

  private static buildToolPlanUserPrompt(
    conditions: RecommendConditions,
    ingredients: string[],
    hasNoIngredients: boolean,
    candidateCount: number
  ): string {
    const lines: string[] = [];
    lines.push('【当前情况】');
    lines.push('- 口味方向：' + conditions.categoryName);
    lines.push('- 可用时间：' + conditions.timeLabel);
    lines.push('- 预算：' + conditions.budgetLabel);
    lines.push('- 已筛出的候选菜数量：' + candidateCount.toString() + ' 道');
    if (hasNoIngredients) {
      lines.push('- 冰箱食材：用户已说明家里没有食材');
    } else if (ingredients.length === 0) {
      lines.push('- 冰箱食材：用户未登记');
    } else {
      lines.push('- 冰箱食材：' + ingredients.join('、'));
    }
    lines.push('');
    lines.push('请输出 tool_calls。');
    return lines.join('\n');
  }

  private static buildSystemPrompt(): string {
    return '你是「懂吃」App 的资深美食顾问。' +
      '用户会给你一份【已经通过硬性约束筛选的候选菜品清单】，' +
      '你的任务是在这个清单内部排序，挑出最适合该用户当下处境的若干道菜，并为每道菜写一句有针对性的推荐理由。\n\n' +
      '必须遵守的规则：\n' +
      '1. 只能从候选清单里选，禁止引入清单之外的任何菜名，禁止编造菜名。\n' +
      '2. 推荐理由要结合用户的具体处境（几人吃、冰箱里已有什么、时间是否紧张、预算是否敏感），' +
      '不要说"营养美味""强烈推荐"这类空话。\n' +
      '3. 理由不超过 30 个字，直接给出判断依据，不要重复菜名。\n' +
      '4. 严格输出 JSON，不要输出任何解释文字、不要用 markdown 代码块包裹。\n' +
      '5. 三道菜必须是不同形态的：不能给三道汤、三道面、三道饭。' +
      '若候选里同类偏多，请主动跨类挑选（例如一道汤 + 一道炒菜 + 一道主食）。\n' +
      '6. 候选清单已按"本地综合得分"从高到低排列。' +
      '在用户处境没有提供明确相反信号时（例如他没说"完全不想动手"），' +
      '不要大幅下调排在前面的候选；如果你确实要下调，必须在理由里说明依据。\n\n' +
      '输出格式：{"items":[{"name":"菜名","score":92,"reason":"理由"}]}\n' +
      'score 是 0-100 的整数，表示"在当前处境下这道菜的适合程度"。';
  }

  private static buildRerankPrompt(
    conditions: RecommendConditions,
    candidates: CandidateDish[],
    profileSummary: string,
    userNote: string
  ): string {
    const lines: string[] = [];

    lines.push('【用户条件】');
    lines.push('- 口味方向：' + conditions.categoryName);
    lines.push('- 时间预算：' + (conditions.time >= 0 ? conditions.timeLabel : '不限'));
    lines.push('- 花费预算：' + (conditions.budget >= 0 ? conditions.budgetLabel : '不限'));
    lines.push('- 忌口限制：' + (conditions.dietLabels.length > 0 ? conditions.dietLabels.join('、') : '无'));
    if (conditions.hasNoIngredients) {
      lines.push('- 家里食材：完全没有食材，需要从零采购');
    } else if (conditions.ingredients.length > 0) {
      lines.push('- 家里现有食材：' + conditions.ingredients.join('、'));
    } else {
      lines.push('- 家里食材：未登记');
    }
    if (userNote.trim().length > 0) {
      lines.push('- 用户补充说明：' + userNote.trim());
    }
    if (profileSummary.trim().length > 0) {
      lines.push('- 历史偏好：' + profileSummary.trim());
    }

    lines.push('');
    lines.push('【候选菜品清单】（只能从这里选，共 ' + candidates.length + ' 道）');
    for (let i = 0; i < candidates.length; i++) {
      const c = candidates[i];
      let line = (i + 1).toString() + '. ' + c.name + '｜' + c.category +
        '｜自己做约' + c.cookTime + '/' + c.cookCost + '元' +
        '｜外卖约' + c.deliveryTime + '/' + c.deliveryCost + '元';
      if (c.requiredIngredients.length > 0) {
        line += '｜需要：' + c.requiredIngredients.join('、');
        line += '（家中已有 ' + c.ownedCount + '/' + c.requiredIngredients.length + ' 样）';
      }
      lines.push(line);
    }

    lines.push('');
    lines.push('请挑选最合适的 ' + RESULT_COUNT + ' 道（不足则按实际数量），按适合程度从高到低输出 JSON。');
    return lines.join('\n');
  }

  // ---------------- 委托：保留这两个测试入口，避免打断既有测试 ----------------

  static validateRerankForTest(
    rawText: string,
    candidates: CandidateDish[],
    conditions: RecommendConditions
  ): RerankItem[] {
    return AiResponseValidator.validateRerankForTest(rawText, candidates, conditions);
  }

  static extractJsonForTest(text: string): string {
    return AiResponseValidator.extractJsonForTest(text);
  }
}
