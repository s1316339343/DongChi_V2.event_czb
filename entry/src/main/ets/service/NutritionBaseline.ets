import { SourceMeta, sourceMeta, SOURCE_COMPOSITION, SOURCE_ESTIMATE } from './DataSourceTag';

/**
 * NutritionBaseline — 营养数据的分层与来源（D6）
 *
 * 现状必须说清楚：**本项目没有接入《中国食物成分表》的授权数据**。
 * 所以这里的分工是：
 *   · INGREDIENT_BASELINE —— 食材级基准值。**目前为空**，因为我没有可核实的权威取值，
 *     不填比填错好：填一个记忆里的数字，会让"成分表"这个标签变成谎言；
 *   · 没有基准的菜品 —— 一律走"区间估算"，并在界面上标 SOURCE_ESTIMATE。
 *
 * 为什么保留这个空表而不是删掉
 * --------------------------
 * 数据通路是 D6 的一半价值：有了 \`dishNutrition()\`，将来把核实的食材值填进
 * INGREDIENT_BASELINE、再给菜品补一份配比，界面上的标签会自动从"估算"变成"成分表"，
 * 不需要改任何页面代码。填数据的成本和写代码的成本分开，才有人愿意去补数据。
 *
 * 补数据的正确姿势（写在这里，避免以后凭印象填）
 * --------------------------------------------
 *   1. 只使用有明确出处的值（图书版次 / 官方数据库条目号），并在注释里写清出处；
 *   2. 食材级用"每 100g 可食部"，不要用"每份"——份量假设因菜而异，无法对齐；
 *   3. 菜品级需要"主料配比"，配比本身就是估算，因此菜品级最多标到"按成分表估算"，
 *      不能标"来自成分表"。
 */

/** 食材级基准：每 100g 可食部的能量（kcal）与蛋白质（g） */
export interface IngredientBaseline {
  /** 食材名（与菜品库 requiredIngredients 一致） */
  name: string;
  kcalPer100g: number;
  proteinPer100g: number;
  /** 出处（必填；空字符串表示"未核实"，会被拒绝使用） */
  source: string;
}

/**
 * 食材级基准表 —— **目前为空**。
 *
 * 刻意留空而不是填"看起来合理"的数字：一旦这里有值，界面就会显示"食物成分表"，
 * 而我没能核实的数字不配这个标签。等有权威取值时按上面的格式补进来即可。
 */
export const INGREDIENT_BASELINE: IngredientBaseline[] = [];

/** 一道菜的营养结论（含来源） */
export interface DishNutrition {
  /** 展示文案，如「约 420–560 kcal」 */
  kcalText: string;
  proteinText: string;
  /** 标签类型（决定界面上的角标） */
  sourceKind: string;
  /** 一到两句话说明依据，供展开区显示 */
  note: string;
}

/** 按名字查食材基准（未核实的不返回） */
export function baselineOf(name: string): IngredientBaseline | null {
  for (const b of INGREDIENT_BASELINE) {
    if (b.name === name && b.source.length > 0) {
      return b;
    }
  }
  return null;
}

/**
 * 估算一道菜的营养。
 *
 * 当前实现：全部返回"区间估算"（因为基准表为空）。
 * 但**区间宽度不是拍脑袋**：按常见家常菜单份 300–500g、油盐与主食搭配差异，
 * 给一个保守的 1.3 倍区间，宁可区间宽，也不给一个假装精确的数字。
 *
 * @param dishName 菜名（仅用于说明文案）
 * @param required 所需食材（用于判断能否走成分表通路）
 */
export function dishNutrition(dishName: string, required: string[]): DishNutrition {
  let covered = 0;
  for (const item of required) {
    if (baselineOf(item) !== null) {
      covered++;
    }
  }
  const canUseComposition = required.length > 0 && covered === required.length;

  if (canUseComposition) {
    // 走到这里说明所有主料都有核实过的基准值 → 可以标"食物成分表"
    // 目前基准表为空，此分支不会被执行；保留它是为了让"补数据即生效"成立。
    let kcal = 0;
    let protein = 0;
    for (const item of required) {
      const b = baselineOf(item);
      if (b !== null) {
        // 主料按每份 120g 粗算；这是一个明确的假设，写在 note 里
        kcal += b.kcalPer100g * 1.2;
        protein += b.proteinPer100g * 1.2;
      }
    }
    const lo = Math.round(kcal * 0.85);
    const hi = Math.round(kcal * 1.15);
    return {
      kcalText: '约 ' + lo.toString() + '–' + hi.toString() + ' kcal',
      proteinText: '蛋白质约 ' + Math.round(protein).toString() + ' g',
      sourceKind: SOURCE_COMPOSITION,
      note: '主料按每份 120g 估算，食材值取自' + '成分表基准表'
    } as DishNutrition;
  }

  return {
    kcalText: '约 350–600 kcal',
    proteinText: '蛋白质约 12–28 g',
    sourceKind: SOURCE_ESTIMATE,
    note: '按常见家常菜单份估算，未逐道核对《中国食物成分表》；需要精确值时请以食物秤与成分表自查'
  } as DishNutrition;
}

/** 便捷：取角标元数据（页面直接用） */
export function nutritionTag(nutrition: DishNutrition): SourceMeta {
  return sourceMeta(nutrition.sourceKind, 0);
}
