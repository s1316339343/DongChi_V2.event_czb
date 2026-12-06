import { AiDish } from '../service/DishTypes';

/**
 * Dish — 推荐结果页使用的菜品展示模型
 *
 * 从 pages/Recommend.ets 抽出：它是**纯数据模型 + 纯函数**，不依赖任何 UI 组件，
 * 但因为定义在页面文件里，任何想复用它（详情页、收藏页、导出逻辑）的地方
 * 都只能反过来 import 一个页面文件，形成"逻辑依赖界面"的倒挂。
 *
 * 抽出的同时保持行为完全一致：metaText 仍是构造期预计算，避免每次渲染重复拼接。
 */
export class Dish {
  name: string = '';
  icon: string = '';
  time: string = '';
  cost: string = '';
  difficulty: string = '';
  hasIngredients: boolean = false;
  cookTime: string = '';
  deliveryTime: string = '';
  cookCost: number = 0;
  deliveryCost: number = 0;
  reason: string = '';
  requiredIngredients: string[] = [];
  /** 预计算的元信息文本（难度/时间/成本）— 避免每次渲染重复拼接 */
  metaText: string = '';
  /** D5：成本是否来自用户回填（决定卡片显示"来自你的记录"还是"估算值"） */
  cookCostFromUser: boolean = false;
  /** D5：用户回填次数 */
  userSamples: number = 0;

  constructor(name: string, icon: string, time: string, cost: string,
    difficulty: string, hasIngredients: boolean, cookTime: string,
    deliveryTime: string, cookCost: number, deliveryCost: number,
    reason: string = '', requiredIngredients: string[] = []) {
    this.name = name;
    this.icon = icon;
    this.time = time;
    this.cost = cost;
    this.difficulty = difficulty;
    this.hasIngredients = hasIngredients;
    this.cookTime = cookTime;
    this.deliveryTime = deliveryTime;
    this.cookCost = cookCost;
    this.deliveryCost = deliveryCost;
    this.reason = reason;
    this.requiredIngredients = requiredIngredients;
    this.metaText = Dish.buildMetaText(difficulty, time, cost);
  }

  /** 难度/时间/成本元信息；成本缺失（空/短横线/null）时不显示成本段 */
  static buildMetaText(difficulty: string, time: string, cost: string): string {
    let s = difficulty + '  ' + time;
    if (cost !== '' && cost !== '-' && cost.toLowerCase() !== 'null') {
      s += '  ～' + cost;
    }
    return s;
  }

  /** 从推荐服务返回的 AiDish 创建展示模型 */
  static fromAiDish(ai: AiDish): Dish {
    const dish = new Dish(
      ai.name, ai.icon, ai.time, ai.cost, ai.difficulty,
      // hasIngredients 是运行时派生值，可能未赋值 → 兜底 false
      ai.hasIngredients === undefined ? false : ai.hasIngredients,
      ai.cookTime, ai.deliveryTime,
      ai.cookCost, ai.deliveryCost, ai.reason,
      ai.requiredIngredients || []
    );
    // D5：把"这条数据从哪来"一起带过去，否则卡片无法区分实测与估算
    dish.cookCostFromUser = ai.cookCostFromUser === undefined ? false : ai.cookCostFromUser;
    dish.userSamples = ai.userSamples === undefined ? 0 : ai.userSamples;
    return dish;
  }
}

/**
 * 决策结果菜品数据（用于保存到数据库 / 通过路由参数传递）
 *
 * 字段名即路由参数名与 JSON 键名，**不可随意改名**：
 * 详情页、购物清单页、历史记录回填都按这些字面量取值。
 */
export interface DishResultData {
  name: string;
  icon: string;
  time: string;
  cost: string;
  difficulty: string;
  hasIngredients: boolean;
  cookTime: string;
  deliveryTime: string;
  cookCost: number;
  deliveryCost: number;
  reason: string;
  requiredIngredients: string[];
}

/** Dish → 可序列化数据 */
export function dishToPayload(d: Dish): DishResultData {
  return {
    name: d.name,
    icon: d.icon,
    time: d.time,
    cost: d.cost,
    difficulty: d.difficulty,
    hasIngredients: d.hasIngredients,
    cookTime: d.cookTime,
    deliveryTime: d.deliveryTime,
    cookCost: d.cookCost,
    deliveryCost: d.deliveryCost,
    reason: d.reason,
    requiredIngredients: d.requiredIngredients,
  };
}
