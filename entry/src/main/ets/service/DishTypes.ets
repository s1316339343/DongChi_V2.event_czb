/**
 * DishTypes - 菜品相关类型定义和常量
 *
 * 从 RecommendService.ets 拆分，包含所有接口和常量定义
 */

// ========== 菜品类型定义 ==========

// 返回的菜品推荐
export interface AiDish {
  name: string;
  icon: string;
  time: string;        // 自己做需要的时间描述，如"15分钟"
  cost: string;        // 自己做成本，如"8元"
  difficulty: string;  // 难度，如"⭐"、"⭐⭐"
  /**
   * 所需食材是否已在家中备齐。
   *
   * 【为什么是可选】这是**运行时**按用户冰箱食材算出来的派生值，
   * 静态菜品库（LocalDishes_*）里不存这一位 —— 早先每道菜都硬编码
   * `hasIngredients: false`，导致本地推荐路径永远显示"需要购买食材"，
   * 而数百条恒为 false 的字面量也纯属冗余（数量随菜品库变化，不写死）。现在只在运行时赋值。
   */
  hasIngredients?: boolean;
  cookTime: string;    // 具体做菜时间，如"15分钟"
  deliveryTime: string; // 外卖配送时间，如"25分钟"
  cookCost: number;    // 自己做花费金额
  deliveryCost: number; // 外卖花费金额
  reason: string;      // 推荐理由
  /**
   * D5：本道的成本/耗时是否来自用户回填的真实记录。
   * 为 true 时界面上的成本角标显示"来自你的 N 次记录"，否则显示"估算值"。
   * 为什么放在 AiDish 而不是另立结构：它是"这一条数据从哪来"的附属信息，
   * 跟着数据走才不会被漏掉。
   */
  cookCostFromUser?: boolean;
  /** 用户回填次数（仅 cookCostFromUser 为 true 时有意义） */
  userSamples?: number;
  requiredIngredients: string[];  // 所需食材列表
}

// 用户条件
export interface RecommendConditions {
  category: number;
  categoryName: string;
  time: number;
  timeLabel: string;
  budget: number;
  budgetLabel: string;
  diet: number[];
  dietLabels: string[];
  ingredients: string[];
  hasNoIngredients: boolean;
}

// 本地菜品（比AiDish多了标签字段用于筛选）
export interface LocalDish extends AiDish {
  category: number;       // 所属口味分类 0-家常清淡 1-重口过瘾 2-健康轻食 3-快餐速食
  isSpicy: boolean;        // 是否辣
  hasCoriander: boolean;   // 是否含香菜
  isSeafood: boolean;      // 是否海鲜
  isVegetarian: boolean;   // 是否素食
  timeRank: number;        // 时间等级 0-10分钟 1-30分钟 2-1小时以上
  budgetRank: number;      // 预算等级 0-10元 1-20元 2-50元 3-不限
}

// 推荐结果：菜品列表 + 来源标识
export interface RecommendResult {
  dishes: AiDish[];
  isLocal: boolean;
  /** AI 失败的具体原因（isLocal 为 true 时填写，用于弹窗告知用户） */
  failReason?: string;
  /**
   * F6：「为什么是这 3 道」的漏斗数据。
   *
   * 口径与 Web 复现台（demo/index.html）保持一致：菜品库 → 硬过滤池 → 送模型候选 → 通过校验。
   * 为什么要有它：用户看到 3 道菜时，唯一能问的问题是"为什么不是别的"，
   * 而这四个数字正好回答了"一共考虑了多少、被什么筛掉了多少、最后剩多少"。
   */
  explain?: RecommendExplain;
}

/** F6 的漏斗数据（全部是确定性计数，不含任何模型输出） */
export interface RecommendExplain {
  /** 菜品库总数 */
  totalDishes: number;
  /** 硬约束（忌口 + 预算）过滤后的合规池 */
  poolSize: number;
  /** 真正送进模型的候选数；本地模式等于 poolSize */
  candidateCount: number;
  /** 最终通过校验、展示给用户的道数 */
  gatePassed: number;
  /** 云端重排耗时（毫秒）；本地模式为 0 */
  rerankMs: number;
  /** 是否走了本地引擎 */
  isLocal: boolean;
  /** 非空表示本次发生过降级，内容是原因 */
  failureReason: string;
}

// 带分数的推荐菜品
export interface ScoredDish {
  dish: LocalDish;
  score: number;
  /**
   * 食材匹配度（0~1）。
   *
   * 【为什么要带出这个中间量】同分并列是本项目实测最严重的排序问题：最高分并列
   * 中位数 23 道、最多 131 道，同分时只靠 sort 的稳定性（即菜品库声明顺序）决定先后。
   * 带出这个值，排序就能用"食材更齐的优先"作为第一层 tie-break，
   * 而不是依赖"作者把谁写在前面"。
   */
  matchRate: number;
}


// ========== 菜品详情类型定义 ==========

// 营养信息
export interface NutritionInfo {
  calories: string;   // 热量，如 "180~250 kcal"
  protein: string;    // 蛋白质，如 "8~15g"
  fat: string;        // 脂肪
  carbs: string;      // 碳水化合物
}

// 菜品详情（步骤 + 营养）
export interface DishDetailInfo {
  steps: string[];           // 文字步骤列表
  nutrition: NutritionInfo;  // 营养估算
}

// ========== 分类标签常量 ==========

export const CATEGORY_NAMES: string[] = ['家常清淡', '重口过瘾', '健康轻食', '快餐速食'];
export const TIME_LABELS: string[] = ['10分钟搞定', '30分钟', '1小时以上'];
export const BUDGET_LABELS: string[] = ['10元以内', '20元以内', '50元以内', '不设限'];
export const DIET_LABELS: string[] = ['不吃辣', '不吃香菜', '不吃海鲜', '素食'];
