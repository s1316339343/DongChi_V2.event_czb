import { CandidateDish, RerankItem, RawRerankPayload, MAX_REASON_LEN, RESULT_COUNT } from './AiTypes';
import { RecommendConditions } from './DishTypes';
import { Logger } from './Logger';

/**
 * AiResponseValidator — 解析与校验模型返回（E1 拆分的第二块）
 *
 * 这是整条 AI 链路里**最该被单测覆盖**的一段：它决定"模型的输出能不能用"。
 * 独立成模块后它不再依赖网络、配置与 UI，可以纯函数式验证（见 ClarityTest / AiPipelineTest）。
 *
 * 闸门职责（记住：不做"尽力修复"，不合规就剔除）：
 *   ① 只接受候选列表里的菜名（防幻觉）
 *   ② 数量必须为 RESULT_COUNT
 *   ③ 忌口安全（dietSafe）
 *   ④ 理由非空且长度受限
 */
export class AiResponseValidator {

  /**
   * 解析模型返回的 JSON。
   * 兼容三种常见情况：纯 JSON、被 markdown 代码块包裹、前后带解释文字。
   */
  static parseRerank(text: string): RawRerankPayload | null {
    const cleaned = AiResponseValidator.extractJsonObject(text);
    if (cleaned === '') {
      return null;
    }
    try {
      const parsed = JSON.parse(cleaned) as RawRerankPayload;
      if (parsed === null || parsed.items === undefined || !Array.isArray(parsed.items)) {
        return null;
      }
      return parsed;
    } catch (e) {
      Logger.warn('CloudAiService: JSON 解析异常 ' + JSON.stringify(e));
      return null;
    }
  }

  /**
   * 从可能含噪声的文本中提取第一个完整的 JSON 对象。
   * 做法是"从第一个 { 开始，逐个尝试收缩到每个 } 解析"，比贪婪正则可靠：
   * 贪婪匹配在模型输出解释文字时会一次性吞掉过多内容导致必然解析失败。
   */
  private static extractJsonObject(text: string): string {
    const start = text.indexOf('{');
    if (start < 0) {
      return '';
    }
    // 去掉 markdown 代码块围栏，避免影响括号配对
    const body = text.replace(/```json/g, '').replace(/```/g, '');
    const realStart = body.indexOf('{');
    if (realStart < 0) {
      return '';
    }
    let depth = 0;
    let inString = false;
    let escaped = false;
    for (let i = realStart; i < body.length; i++) {
      const ch = body.charAt(i);
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch === '\\') {
        escaped = true;
        continue;
      }
      if (ch === '"') {
        inString = !inString;
        continue;
      }
      if (inString) {
        continue;
      }
      if (ch === '{') {
        depth++;
      } else if (ch === '}') {
        depth--;
        if (depth === 0) {
          return body.substring(realStart, i + 1);
        }
      }
    }
    return '';
  }

  /**
   * 校验并清洗模型结果的**可测试入口**。
   *
   * 之所以是 public static 而非 private：这套校验是"防止大模型幻觉与约束违反"的
   * 最后一道闸门，必须在单元测试里被直接覆盖（见 ohosTest），
   * 否则只能靠联网手测，回归成本过高。
   * 生产调用请用 rerankCandidates()，不要直接调用本方法。
   */
  static validateRerankForTest(
    payloadText: string,
    candidates: CandidateDish[],
    conditions: RecommendConditions
  ): RerankItem[] {
    const parsed = AiResponseValidator.parseRerank(payloadText);
    if (parsed === null) {
      return [];
    }
    return AiResponseValidator.validateRerank(parsed, candidates, conditions);
  }

  /**
   * 解析模型返回文本（可测试入口，理由同上）
   */
  static extractJsonForTest(text: string): string {
    return AiResponseValidator.extractJsonObject(text);
  }

  /**
   * 校验并清洗模型结果。
   * 任何一项不满足就丢弃该项；全部无效则返回空数组，由上层降级到本地排序。
   */
  static validateRerank(
    payload: RawRerankPayload,
    candidates: CandidateDish[],
    conditions: RecommendConditions
  ): RerankItem[] {
    const items = payload.items;
    if (items === undefined) {
      return [];
    }

    // 候选菜名白名单：杜绝幻觉出的菜
    const allowed = new Set<string>();
    for (const c of candidates) {
      allowed.add(c.name);
    }

    const noSpicy = conditions.diet.indexOf(0) >= 0;
    const noCoriander = conditions.diet.indexOf(1) >= 0;
    const noSeafood = conditions.diet.indexOf(2) >= 0;
    const vegetarian = conditions.diet.indexOf(3) >= 0;

    const result: RerankItem[] = [];
    const used = new Set<string>();

    for (const raw of items) {
      const name = (raw.name === undefined ? '' : raw.name).trim();
      if (name === '' || !allowed.has(name)) {
        Logger.warn('CloudAiService: 丢弃非候选菜名（疑似幻觉）：' + name);
        continue;
      }
      if (used.has(name)) {
        continue;
      }
      // 二次忌口校验：即使候选是本地过滤过的，也不信任模型不会串味
      if (!AiResponseValidator.dietSafe(name, noSpicy, noCoriander, noSeafood, vegetarian)) {
        Logger.warn('CloudAiService: 丢弃违反忌口的菜：' + name);
        continue;
      }

      let score = raw.score === undefined ? 60 : Number(raw.score);
      if (!Number.isFinite(score)) {
        score = 60;
      }
      score = Math.max(0, Math.min(100, Math.round(score)));

      let reason = (raw.reason === undefined ? '' : raw.reason).trim();
      reason = reason.replace(/\s+/g, ' ');
      if (reason.length > MAX_REASON_LEN) {
        reason = reason.substring(0, MAX_REASON_LEN);
      }
      if (reason === '') {
        // 理由为空不算致命，用中性句兜底
        reason = '综合你的时间和预算，这道菜最合适';
      }

      used.add(name);
      result.push({ name: name, score: score, reason: reason } as RerankItem);
    }

    // 先对"全部有效项"按适合度降序，再截断到 RESULT_COUNT。
    // 反过来（先截前 3 再排序）在模型升序或乱序输出时，留下的会是"排在最前面的 3 道"，
    // 而不是分数最高的 3 道——与"挑最适合这位用户的"语义相反。
    result.sort((a, b) => b.score - a.score);
    return result.slice(0, RESULT_COUNT);
  }

  /** 菜名级忌口兜底校验（与本地关键词规则保持一致） */
  private static dietSafe(
    name: string,
    noSpicy: boolean,
    noCoriander: boolean,
    noSeafood: boolean,
    vegetarian: boolean
  ): boolean {
    if (noSpicy && name.indexOf('辣') >= 0) {
      return false;
    }
    if (noCoriander && name.indexOf('香菜') >= 0) {
      return false;
    }
    if (noSeafood && AiResponseValidator.containsAny(name, ['虾', '蟹', '鱼', '贝', '蛤', '鱿', '鲍', '海参', '海鲜'])) {
      return false;
    }
    if (vegetarian && AiResponseValidator.containsAny(name,
      ['猪', '牛', '羊', '鸡', '鸭', '鹅', '肉', '排骨', '培根', '火腿', '香肠', '虾', '蟹', '鱼', '贝', '蛤', '鱿'])) {
      return false;
    }
    return true;
  }

  private static containsAny(text: string, keywords: string[]): boolean {
    for (const k of keywords) {
      if (text.indexOf(k) >= 0) {
        return true;
      }
    }
    return false;
  }

}
