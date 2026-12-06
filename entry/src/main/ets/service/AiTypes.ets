/**
 * AiTypes — 云 AI 相关的类型与数值常量（E1 拆分的公共底座）
 *
 * 为什么单独成文件：CloudAiService 原先 1000+ 行，同时承担配置持久化、提示词构造、
 * 响应解析与校验、HTTP 调用四件事。类型与常量是最没有争议的一部分，抽出来之后，
 * 另外三个模块（PromptBuilder / Validator / HttpClient）才能各自只依赖它、互不依赖。
 *
 * 注意两点（都是上次重构踩过的坑）：
 *   1. **所有 interface 必须 export**。没导出时新文件 import 不到，ArkTS 会把它们当 any，
 *      报出一连串 arkts-no-any-unknown，而不是报"找不到类型"，非常难定位。
 *   2. 这里同时是**数值常量的唯一真源**。scripts/verify.mjs 会校验其它三个文件里
 *      同名常量与这里一致，防止拆分后数值漂移。
 */

export const CONNECT_TIMEOUT_MS = 8000;
export const READ_TIMEOUT_MS = 60000;
/** 返回给用户的菜品数量 */
export const RESULT_COUNT = 3;
/** 推荐理由长度上限（防止模型长篇大论撑坏卡片布局） */
export const MAX_REASON_LEN = 40;

/** 候选菜品（送给模型重排的精简结构，只带模型判断所需的字段） */
export interface CandidateDish {
  name: string;
  icon: string;
  category: string;
  cookTime: string;
  cookCost: number;
  deliveryTime: string;
  deliveryCost: number;
  requiredIngredients: string[];
  /** 家里已有的所需食材数量 */
  ownedCount: number;
  /** 本地评分（供模型参考，不要求它照抄） */
  localScore: number;
}

/** 模型重排后的结果 */
export interface RerankItem {
  name: string;
  /** 0~100，模型对"最适合这位用户"的主观打分 */
  score: number;
  /** 个性化推荐理由（面向用户展示） */
  reason: string;
}

/** 重排调用的结果 */
export interface RerankResult {
  ok: boolean;
  items: RerankItem[];
  /** 失败原因（ok 为 false 时填写） */
  failReason: string;
}

/**
 * 流式增量回调：模型每吐出一段文本就对调用方触发一次。
 * UI 用它把"AI 正在生成"变成用户可见的实时过程，而不是一个转圈的菊花。
 */
export type DeltaListener = (delta: string) => void;

/** 设置页使用的 AI 配置 */
export interface CloudAiConfig {
  apiKey: string;
  model: string;
  enabled: boolean;
  baseUrl: string;
}

/** 连接检测结果 */
export interface CloudAiTestResult {
  ok: boolean;
  message: string;
  /** 实测耗时（毫秒） */
  latencyMs: number;
}

// ===== HTTP 请求体结构 =====
export interface ChatMessage {
  role: string;
  content: string;
}

export interface ChatRequestBody {
  model: string;
  messages: ChatMessage[];
  temperature: number;
  max_tokens: number;
  /** true 时服务端以 SSE 逐段返回（stream: true） */
  stream?: boolean;
  response_format?: ResponseFormat;
}

export interface ResponseFormat {
  type: string;
}

export interface ChoiceMessage {
  content?: string;
}

export interface ChatChoice {
  message?: ChoiceMessage;
}

export interface ChatResponse {
  choices?: ChatChoice[];
  error?: ChatError;
}

export interface ChatError {
  message?: string;
  code?: string;
}

// ===== 流式（SSE）响应结构：choices[0].delta.content =====
export interface DeltaContent {
  content?: string;
}

export interface DeltaChoice {
  delta?: DeltaContent;
}

export interface StreamChatResponse {
  choices?: DeltaChoice[];
}

/** 模型返回的单项（解析目标，字段全部可选以便逐项校验） */
export interface RawRerankItem {
  name?: string;
  score?: number;
  reason?: string;
}

export interface RawRerankPayload {
  items?: RawRerankItem[];
}
