/**
 * DbService - 使用 relationalStore API 的本地数据库服务
 *
 * 功能：
 * 1. 存储决策记录（决策条件 + 推荐结果）
 * 2. 收藏/取消收藏菜品
 * 3. 查询历史决策记录和收藏列表
 *
 * 纯本地，无任何联网调用
 */
import { relationalStore } from '@kit.ArkData';
import { Logger } from './Logger';
import { common } from '@kit.AbilityKit';

// ===== 数据库表定义 =====

/** 决策记录表名 */
const TABLE_DECISIONS = 'decision_records';
/** 收藏表名 */
const TABLE_FAVORITES = 'favorites';

/** 数据库配置 */
const STORE_CONFIG: relationalStore.StoreConfig = {
  name: 'dongchi.db',
  securityLevel: relationalStore.SecurityLevel.S1,
};

/** 建表 SQL */
const CREATE_TABLE_DECISIONS_SQL =
  `CREATE TABLE IF NOT EXISTS ${TABLE_DECISIONS} (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category INTEGER NOT NULL,
    categoryName TEXT NOT NULL,
    time INTEGER,
    timeLabel TEXT,
    budget INTEGER,
    budgetLabel TEXT,
    diet TEXT,
    dietLabels TEXT,
    ingredients TEXT,
    hasNoIngredients INTEGER DEFAULT 0,
    results TEXT NOT NULL,
    createdAt TEXT NOT NULL
  )`;

const CREATE_TABLE_FAVORITES_SQL =
  `CREATE TABLE IF NOT EXISTS ${TABLE_FAVORITES} (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    dishName TEXT NOT NULL,
    dishIcon TEXT,
    time TEXT,
    cost TEXT,
    difficulty TEXT,
    hasIngredients INTEGER DEFAULT 0,
    cookTime TEXT,
    deliveryTime TEXT,
    cookCost REAL DEFAULT 0,
    deliveryCost REAL DEFAULT 0,
    reason TEXT,
    decisionId INTEGER,
    createdAt TEXT NOT NULL,
    FOREIGN KEY (decisionId) REFERENCES ${TABLE_DECISIONS}(id) ON DELETE SET NULL
  )`;

/** 多冰箱列表建表 SQL — 每个冰箱一条记录，name 为冰箱名称 */
const TABLE_FRIDGE_LIST = 'fridge_list';

/**
 * D5：用户回填的"实际花费 / 实际耗时"。
 *
 * 为什么用一张独立表而不是给菜品库加字段：菜品库是编译进包的静态数据，
 * 用户回填是运行时数据，两者生命周期完全不同（前者随版本更新、后者属于用户）。
 * 用 dishName 做唯一键，同一道菜多次回填就累加 samples 并取平均。
 */
const TABLE_DISH_ACTUAL = 'dish_actual';
const CREATE_TABLE_FRIDGE_LIST_SQL =
  `CREATE TABLE IF NOT EXISTS ${TABLE_FRIDGE_LIST} (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    ingredients TEXT NOT NULL DEFAULT '[]',
    updatedAt TEXT NOT NULL
  )`;

const CREATE_TABLE_DISH_ACTUAL_SQL =
  `CREATE TABLE IF NOT EXISTS ${TABLE_DISH_ACTUAL} (
    dishName TEXT PRIMARY KEY,
    cookCost REAL NOT NULL,
    cookMinutes INTEGER NOT NULL,
    samples INTEGER NOT NULL DEFAULT 1,
    updatedAt TEXT NOT NULL
  )`;

// ===== 数据接口 =====

/** D5：一道菜的一条实际记录（同一道菜会被平均合并） */
export interface DishActual {
  dishName: string;
  /** 实际自做花费（元） */
  cookCost: number;
  /** 实际自做耗时（分钟） */
  cookMinutes: number;
  /** 回填次数 */
  samples: number;
  updatedAt: string;
}

/** 决策记录数据结构 */
export interface DecisionRecord {
  id?: number;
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
  results: string; // JSON 字符串：推荐菜品的完整数据
  createdAt: string;
}

/** 收藏菜品数据结构 */
export interface FavoriteDish {
  id?: number;
  dishName: string;
  dishIcon: string;
  time: string;
  cost: string;
  difficulty: string;
  hasIngredients: boolean;
  cookTime: string;
  deliveryTime: string;
  cookCost: number;
  deliveryCost: number;
  reason: string;
  decisionId?: number;
  createdAt: string;
}

/** 冰箱数据结构 */
export interface FridgeInfo {
  id: number;
  name: string;
  ingredients: string[];
  updatedAt: string;
}

// ===== 数据库服务 =====

export class DbService {
  private static rdbStore: relationalStore.RdbStore | null = null;

  /**
   * 初始化数据库（建表）
   *
   * 任何一步失败都必须给出明确日志再抛出：调用方（页面）原本只能看到一个
   * 无上下文的异常，排查时无法区分「拿不到 RdbStore」和「建表 SQL 失败」。
   */
  static async init(context: common.Context): Promise<void> {
    if (DbService.rdbStore) {
      return;
    }
    try {
      DbService.rdbStore = await relationalStore.getRdbStore(context, STORE_CONFIG);
      await DbService.rdbStore.executeSql(CREATE_TABLE_DECISIONS_SQL);
      await DbService.rdbStore.executeSql(CREATE_TABLE_FAVORITES_SQL);
      await DbService.rdbStore.executeSql(CREATE_TABLE_FRIDGE_LIST_SQL);
    await DbService.rdbStore.executeSql(CREATE_TABLE_DISH_ACTUAL_SQL);
      Logger.info('DbService: 数据库初始化成功');
    } catch (error) {
      DbService.rdbStore = null;
      Logger.error('DbService: 数据库初始化失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 确保数据库已初始化
   */
  private static async ensureDb(context: common.Context): Promise<relationalStore.RdbStore> {
    if (!DbService.rdbStore) {
      await DbService.init(context);
    }
    return DbService.rdbStore!;
  }

  /**
   * 安全释放 ResultSet。
   *
   * close() 自身在异常路径上也可能抛（底层 statement 已失效等）。
   * 若在 finally 里裸调，会覆盖掉真正的业务异常，让排查彻底失去线索，
   * 因此这里单独吞掉并降级为 warn。
   */
  private static closeQuietly(rs: relationalStore.ResultSet): void {
    try {
      rs.close();
    } catch (error) {
      Logger.warn('DbService: 释放 ResultSet 失败 ' + JSON.stringify(error));
    }
  }

  // ========== 决策记录操作 ==========

  /**
   * 保存一条决策记录
   * @returns 新记录的 id
   */
  static async saveDecision(context: common.Context, record: DecisionRecord): Promise<number> {
    try {
      const db = await DbService.ensureDb(context);
      const now = new Date().toISOString();

      const valueBucket: relationalStore.ValuesBucket = {
        category: record.category,
        categoryName: record.categoryName,
        time: record.time,
        timeLabel: record.timeLabel,
        budget: record.budget,
        budgetLabel: record.budgetLabel,
        diet: JSON.stringify(record.diet),
        dietLabels: JSON.stringify(record.dietLabels),
        ingredients: JSON.stringify(record.ingredients),
        hasNoIngredients: record.hasNoIngredients ? 1 : 0,
        results: record.results,
        createdAt: now,
      };

      const rowId = await db.insert(TABLE_DECISIONS, valueBucket);
      Logger.info(`DbService: 决策记录已保存，id=${rowId}`);
      return rowId;
    } catch (error) {
      Logger.error('DbService: 保存决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 查询所有决策记录（按时间倒序）
   */
  static async getAllDecisions(context: common.Context): Promise<DecisionRecord[]> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_DECISIONS);
      predicates.orderByDesc('createdAt');

      const resultSet = await db.query(predicates, [
        'id', 'category', 'categoryName', 'time', 'timeLabel',
        'budget', 'budgetLabel', 'diet', 'dietLabels',
        'ingredients', 'hasNoIngredients', 'results', 'createdAt',
      ]);

      try {
        const records: DecisionRecord[] = [];
        while (resultSet.goToNextRow()) {
          records.push(DbService.parseDecisionResult(resultSet));
        }
        return records;
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 查询最近 N 条决策记录（按时间倒序）
   * 用于构建用户偏好画像（P1 偏好学习），避免每次全量加载决策表
   */
  static async getRecentDecisions(context: common.Context, limit: number): Promise<DecisionRecord[]> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_DECISIONS);
      predicates.orderByDesc('createdAt');
      predicates.limitAs(limit);

      const resultSet = await db.query(predicates, [
        'id', 'category', 'categoryName', 'time', 'timeLabel',
        'budget', 'budgetLabel', 'diet', 'dietLabels',
        'ingredients', 'hasNoIngredients', 'results', 'createdAt',
      ]);

      try {
        const records: DecisionRecord[] = [];
        while (resultSet.goToNextRow()) {
          records.push(DbService.parseDecisionResult(resultSet));
        }
        return records;
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询最近决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 删除一条决策记录（同时删除关联的收藏）
   */
  static async deleteDecision(context: common.Context, id: number): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);

      // 先删除关联的收藏
      const favPred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      favPred.equalTo('decisionId', id);
      await db.delete(favPred);

      // 再删除决策记录
      const pred = new relationalStore.RdbPredicates(TABLE_DECISIONS);
      pred.equalTo('id', id);
      await db.delete(pred);
      Logger.info(`DbService: 决策记录已删除，id=${id}`);
    } catch (error) {
      Logger.error('DbService: 删除决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 将 ResultSet 解析为 DecisionRecord
   */
  private static parseDecisionResult(rs: relationalStore.ResultSet): DecisionRecord {
    try {
      return {
        id: rs.getLong(rs.getColumnIndex('id')),
        category: rs.getLong(rs.getColumnIndex('category')),
        categoryName: rs.getString(rs.getColumnIndex('categoryName')),
        time: rs.getLong(rs.getColumnIndex('time')),
        timeLabel: rs.getString(rs.getColumnIndex('timeLabel')),
        budget: rs.getLong(rs.getColumnIndex('budget')),
        budgetLabel: rs.getString(rs.getColumnIndex('budgetLabel')),
        diet: JSON.parse(rs.getString(rs.getColumnIndex('diet')) || '[]') as number[],
        dietLabels: JSON.parse(rs.getString(rs.getColumnIndex('dietLabels')) || '[]') as string[],
        ingredients: JSON.parse(rs.getString(rs.getColumnIndex('ingredients')) || '[]') as string[],
        hasNoIngredients: rs.getLong(rs.getColumnIndex('hasNoIngredients')) === 1,
        results: rs.getString(rs.getColumnIndex('results')),
        createdAt: rs.getString(rs.getColumnIndex('createdAt')),
      };
    } catch (error) {
      // 单行损坏不应该让整张表读不出来，但静默跳过会隐藏数据问题，
      // 因此记录明确上下文后继续抛出，由上层决定是否整体降级。
      Logger.error('DbService: 解析决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  // ========== 收藏操作 ==========

  /**
   * 收藏一道菜
   * @returns 新收藏的 id；如果已存在则返回现有 id
   */
  static async addFavorite(context: common.Context, dish: FavoriteDish): Promise<number> {
    try {
      const db = await DbService.ensureDb(context);

      // 检查是否已收藏（按菜品名查重）
      const checkPred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      checkPred.equalTo('dishName', dish.dishName);
      const existing = await db.query(checkPred, ['id']);
      try {
        if (existing.goToFirstRow()) {
          const existingId = existing.getLong(existing.getColumnIndex('id'));
          Logger.info(`DbService: 菜品已收藏，id=${existingId}`);
          return existingId;
        }
      } finally {
        DbService.closeQuietly(existing);
      }

      const now = new Date().toISOString();
      const valueBucket: relationalStore.ValuesBucket = {
        dishName: dish.dishName,
        dishIcon: dish.dishIcon,
        time: dish.time,
        cost: dish.cost,
        difficulty: dish.difficulty,
        hasIngredients: dish.hasIngredients ? 1 : 0,
        cookTime: dish.cookTime,
        deliveryTime: dish.deliveryTime,
        cookCost: dish.cookCost,
        deliveryCost: dish.deliveryCost,
        reason: dish.reason,
        decisionId: dish.decisionId ?? null,
        createdAt: now,
      };

      const rowId = await db.insert(TABLE_FAVORITES, valueBucket);
      Logger.info(`DbService: 收藏成功，id=${rowId}`);
      return rowId;
    } catch (error) {
      Logger.error('DbService: 收藏失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 取消收藏（按菜品名删除）
   */
  static async removeFavorite(context: common.Context, dishName: string): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);
      const pred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      pred.equalTo('dishName', dishName);
      await db.delete(pred);
      Logger.info(`DbService: 已取消收藏，dishName=${dishName}`);
    } catch (error) {
      Logger.error('DbService: 取消收藏失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 查询某道菜是否已收藏
   */
  static async isFavorited(context: common.Context, dishName: string): Promise<boolean> {
    try {
      const db = await DbService.ensureDb(context);
      const pred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      pred.equalTo('dishName', dishName);
      const resultSet = await db.query(pred, ['id']);
      try {
        return resultSet.goToFirstRow();
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询收藏状态失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 查询所有收藏（按收藏时间倒序）
   */
  static async getAllFavorites(context: common.Context): Promise<FavoriteDish[]> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      predicates.orderByDesc('createdAt');

      const resultSet = await db.query(predicates, [
        'id', 'dishName', 'dishIcon', 'time', 'cost', 'difficulty',
        'hasIngredients', 'cookTime', 'deliveryTime',
        'cookCost', 'deliveryCost', 'reason', 'decisionId', 'createdAt',
      ]);

      try {
        const favorites: FavoriteDish[] = [];
        while (resultSet.goToNextRow()) {
          favorites.push(DbService.parseFavoriteResult(resultSet));
        }
        return favorites;
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询收藏列表失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 将 ResultSet 解析为 FavoriteDish
   */
  private static parseFavoriteResult(rs: relationalStore.ResultSet): FavoriteDish {
    try {
      const decisionIdIdx = rs.getColumnIndex('decisionId');
      const decisionIdValue: number | undefined = rs.isColumnNull(decisionIdIdx) ? undefined : rs.getLong(decisionIdIdx);
      return {
        id: rs.getLong(rs.getColumnIndex('id')),
        dishName: rs.getString(rs.getColumnIndex('dishName')),
        dishIcon: rs.getString(rs.getColumnIndex('dishIcon')),
        time: rs.getString(rs.getColumnIndex('time')),
        cost: rs.getString(rs.getColumnIndex('cost')),
        difficulty: rs.getString(rs.getColumnIndex('difficulty')),
        hasIngredients: rs.getLong(rs.getColumnIndex('hasIngredients')) === 1,
        cookTime: rs.getString(rs.getColumnIndex('cookTime')),
        deliveryTime: rs.getString(rs.getColumnIndex('deliveryTime')),
        cookCost: rs.getDouble(rs.getColumnIndex('cookCost')),
        deliveryCost: rs.getDouble(rs.getColumnIndex('deliveryCost')),
        reason: rs.getString(rs.getColumnIndex('reason')),
        decisionId: decisionIdValue,
        createdAt: rs.getString(rs.getColumnIndex('createdAt')),
      };
    } catch (error) {
      Logger.error('DbService: 解析收藏记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }


  // ========== 冰箱食材操作（多冰箱） ==========

  /**
   * 将当前行解析为 FridgeInfo。
   *
   * 抽出来的原因：getAllFridges 与 getFridgeById 原本各自内联了同一段
   * 「读 ingredients JSON → 容错解析 → 组装对象」逻辑，字段增删要改两处。
   */
  private static parseFridgeRow(rs: relationalStore.ResultSet): FridgeInfo {
    let ingredients: string[] = [];
    try {
      const jsonStr = rs.getString(rs.getColumnIndex('ingredients'));
      ingredients = JSON.parse(jsonStr || '[]') as string[];
    } catch (error) {
      // 单个冰箱的食材 JSON 损坏不应影响整个列表，降级为空冰箱并记录
      Logger.warn('DbService: 冰箱食材 JSON 解析失败，已按空列表处理 ' + JSON.stringify(error));
      ingredients = [];
    }
    try {
      return {
        id: rs.getLong(rs.getColumnIndex('id')),
        name: rs.getString(rs.getColumnIndex('name')),
        ingredients: ingredients,
        updatedAt: rs.getString(rs.getColumnIndex('updatedAt')),
      };
    } catch (error) {
      Logger.error('DbService: 解析冰箱记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 获取所有冰箱列表
   */
  static async getAllFridges(context: common.Context): Promise<FridgeInfo[]> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_FRIDGE_LIST);
      predicates.orderByDesc('updatedAt');
      const resultSet = await db.query(predicates, ['id', 'name', 'ingredients', 'updatedAt']);
      try {
        const fridges: FridgeInfo[] = [];
        while (resultSet.goToNextRow()) {
          fridges.push(DbService.parseFridgeRow(resultSet));
        }
        return fridges;
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询冰箱列表失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 根据 id 获取单个冰箱
   */
  static async getFridgeById(context: common.Context, id: number): Promise<FridgeInfo | null> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_FRIDGE_LIST);
      predicates.equalTo('id', id);
      const resultSet = await db.query(predicates, ['id', 'name', 'ingredients', 'updatedAt']);
      try {
        return resultSet.goToFirstRow() ? DbService.parseFridgeRow(resultSet) : null;
      } finally {
        DbService.closeQuietly(resultSet);
      }
    } catch (error) {
      Logger.error('DbService: 查询单个冰箱失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 自动生成下一个冰箱名称（冰箱一、冰箱二……）
   */
  // ==================== D5：实际花费 / 耗时 ====================

  /**
   * 保存一次回填。同一道菜多次回填 → 取加权平均（samples 累加）。
   * 为什么平均而不是覆盖：单次可能记错，平均能抵消一部分噪声；
   * 同时保留 samples，界面才能显示"来自你的 N 次记录"。
   */
  static async saveDishActual(context: common.Context, dishName: string, cookCost: number,
    cookMinutes: number): Promise<void> {
    try {
    if (dishName === '' || cookCost < 0 || cookMinutes <= 0) {
      return;
    }
    const db = await DbService.ensureDb(context);
    const now = new Date().toISOString();
    const existing = await DbService.getDishActual(context, dishName);
    if (existing === null) {
      const bucket: relationalStore.ValuesBucket = {
        dishName: dishName,
        cookCost: cookCost,
        cookMinutes: cookMinutes,
        samples: 1,
        updatedAt: now
      };
      await db.insert(TABLE_DISH_ACTUAL, bucket);
      return;
    }
    const samples = existing.samples + 1;
    const avgCost = (existing.cookCost * existing.samples + cookCost) / samples;
    const avgMin = Math.round((existing.cookMinutes * existing.samples + cookMinutes) / samples);
    const pred = new relationalStore.RdbPredicates(TABLE_DISH_ACTUAL);
    pred.equalTo('dishName', dishName);
    const bucket: relationalStore.ValuesBucket = {
      cookCost: Math.round(avgCost * 10) / 10,
      cookMinutes: avgMin,
      samples: samples,
      updatedAt: now
    };
    await db.update(bucket, pred);
    } catch (e) {
      // E8：rdb 的 insert/update/query 都可能抛异常，统一收口并记录，
      // 不让它冒到页面层——回填/读取失败不该影响用户看菜。
      Logger.warn('DbService: saveDishActual 失败 ' +
        (e instanceof Error ? e.message : JSON.stringify(e)));
      return;
  }
  }

  /** 读一道菜的实际记录；没有则返回 null（调用方据此保持估算值） */
  static async getDishActual(context: common.Context, dishName: string): Promise<DishActual | null> {
    try {
    const db = await DbService.ensureDb(context);
    const pred = new relationalStore.RdbPredicates(TABLE_DISH_ACTUAL);
    pred.equalTo('dishName', dishName);
    const rs = await db.query(pred, ['dishName', 'cookCost', 'cookMinutes', 'samples', 'updatedAt']);
    try {
      if (!rs.goToFirstRow()) {
        return null;
      }
      return {
        dishName: rs.getString(rs.getColumnIndex('dishName')),
        cookCost: rs.getDouble(rs.getColumnIndex('cookCost')),
        cookMinutes: rs.getLong(rs.getColumnIndex('cookMinutes')),
        samples: rs.getLong(rs.getColumnIndex('samples')),
        updatedAt: rs.getString(rs.getColumnIndex('updatedAt'))
      } as DishActual;
    } finally {
      DbService.closeQuietly(rs);
    }
    } catch (e) {
      // E8：rdb 的 query/insert/update 都可能抛异常，统一收口并记录，
      // 不让它冒到页面层——读取失败不该影响用户看菜。
      Logger.warn('DbService: getDishActual 失败 ' +
        (e instanceof Error ? e.message : JSON.stringify(e)));
      return null;
  }
  }

  /** 一次读出全部实际记录（推荐时批量覆盖用，避免每道菜查一次库） */
  static async getAllDishActuals(context: common.Context): Promise<DishActual[]> {
    try {
    const db = await DbService.ensureDb(context);
    const pred = new relationalStore.RdbPredicates(TABLE_DISH_ACTUAL);
    const rs = await db.query(pred, ['dishName', 'cookCost', 'cookMinutes', 'samples', 'updatedAt']);
    const list: DishActual[] = [];
    try {
      while (rs.goToNextRow()) {
        list.push({
          dishName: rs.getString(rs.getColumnIndex('dishName')),
          cookCost: rs.getDouble(rs.getColumnIndex('cookCost')),
          cookMinutes: rs.getLong(rs.getColumnIndex('cookMinutes')),
          samples: rs.getLong(rs.getColumnIndex('samples')),
          updatedAt: rs.getString(rs.getColumnIndex('updatedAt'))
        } as DishActual);
      }
    } finally {
      DbService.closeQuietly(rs);
    }
    return list;
    } catch (e) {
      // E8：rdb 的 query/insert/update 都可能抛异常，统一收口并记录，
      // 不让它冒到页面层——读取失败不该影响用户看菜。
      Logger.warn('DbService: getAllDishActuals 失败 ' +
        (e instanceof Error ? e.message : JSON.stringify(e)));
      return [];
  }
  }

  static async getNextFridgeName(context: common.Context): Promise<string> {
    const fridges = await DbService.getAllFridges(context);
    const count = fridges.length;
    const chineseNums = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十'];
    if (count < chineseNums.length) {
      return '冰箱' + chineseNums[count];
    }
    return '冰箱' + (count + 1);
  }

  /**
   * 添加一个新冰箱
   * @returns 新冰箱的 id
   */
  static async addFridge(context: common.Context, name: string, ingredients: string[]): Promise<number> {
    try {
      const db = await DbService.ensureDb(context);
      const now = new Date().toISOString();
      const valueBucket: relationalStore.ValuesBucket = {
        name: name,
        ingredients: JSON.stringify(ingredients),
        updatedAt: now,
      };
      const rowId = await db.insert(TABLE_FRIDGE_LIST, valueBucket);
      Logger.info(`DbService: 冰箱已创建，id=${rowId}, name=${name}`);
      return rowId;
    } catch (error) {
      Logger.error('DbService: 创建冰箱失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 更新冰箱食材
   */
  static async updateFridge(context: common.Context, id: number, name: string | null, ingredients: string[]): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);
      const now = new Date().toISOString();
      const valueBucket: relationalStore.ValuesBucket = {
        ingredients: JSON.stringify(ingredients),
        updatedAt: now,
      };
      if (name !== null) {
        valueBucket['name'] = name;
      }
      const predicates = new relationalStore.RdbPredicates(TABLE_FRIDGE_LIST);
      predicates.equalTo('id', id);
      await db.update(valueBucket, predicates);
      Logger.info(`DbService: 冰箱已更新，id=${id}`);
    } catch (error) {
      Logger.error('DbService: 更新冰箱失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 删除冰箱
   */
  static async deleteFridge(context: common.Context, id: number): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);
      const predicates = new relationalStore.RdbPredicates(TABLE_FRIDGE_LIST);
      predicates.equalTo('id', id);
      await db.delete(predicates);
      Logger.info(`DbService: 冰箱已删除，id=${id}`);
    } catch (error) {
      Logger.error('DbService: 删除冰箱失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  // ========== 批量删除操作 ==========

  /**
   * 删除所有决策记录（同时删除关联的收藏）
   */
  static async deleteAllDecisions(context: common.Context): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);

      // 删除所有关联收藏（匹配任何 decisionId > 0 或非空）
      const favPred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      favPred.isNotNull('decisionId');
      await db.delete(favPred);

      // 删除所有决策记录
      const pred = new relationalStore.RdbPredicates(TABLE_DECISIONS);
      await db.delete(pred);
      Logger.info('DbService: 所有决策记录已删除');
    } catch (error) {
      Logger.error('DbService: 清空决策记录失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 删除所有收藏
   */
  static async deleteAllFavorites(context: common.Context): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);
      const pred = new relationalStore.RdbPredicates(TABLE_FAVORITES);
      await db.delete(pred);
      Logger.info('DbService: 所有收藏已删除');
    } catch (error) {
      Logger.error('DbService: 清空收藏失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }

  /**
   * 删除所有冰箱
   */
  static async deleteAllFridges(context: common.Context): Promise<void> {
    try {
      const db = await DbService.ensureDb(context);
      const pred = new relationalStore.RdbPredicates(TABLE_FRIDGE_LIST);
      await db.delete(pred);
      Logger.info('DbService: 所有冰箱已删除');
    } catch (error) {
      Logger.error('DbService: 清空冰箱失败 ' + JSON.stringify(error));
      throw error as Error;
    }
  }
}
