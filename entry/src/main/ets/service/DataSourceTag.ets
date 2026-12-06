/**
 * DataSourceTag — 数据来源角标（D7）
 *
 * 为什么需要它
 * -----------
 * 界面上有很多"看起来一样可信"的数字：自做成本、外卖价、步骤、营养。
 * 但它们的来源完全不同：
 *   · 成本是菜品库里的**估算值**（不是菜市场小票，也不是外卖实时价）；
 *   · 步骤是**通用做法**（同一套方法池套用到多道菜）；
 *   · 营养若是区间值，就只是**区间里取的一个数**；
 *   · 只有用户自己回填的"实际花了多少、实际用了多久"才是**真实记录**。
 * 不标来源的后果是：用户把估算当实测，一旦发现不准，整套系统的可信度都塌了。
 * 所以每个数字旁边都必须能回答"这是怎么来的"。
 *
 * 四类来源用同一套视觉语言：小圆点 + 短文案，颜色区分可信度层级。
 * 不用 emoji：emoji 在不同设备上字形差异大，且与品牌色不搭。
 */

/** 来源类型（用字符串常量而不是 enum，方便在 @Prop 里传递） */
export const SOURCE_ESTIMATE = 'estimate';       // 估算（菜品库字段）
export const SOURCE_GENERIC = 'generic';         // 通用做法（模板步骤）
export const SOURCE_COMPOSITION = 'composition'; // 食物成分表
export const SOURCE_USER = 'user';               // 来自你的记录

export interface SourceMeta {
  label: string;
  color: string;
  bg: string;
}

/** 把来源类型翻成文案与配色（集中一处，避免各页面各写一套） */
export function sourceMeta(kind: string, samples: number = 0): SourceMeta {
  if (kind === SOURCE_USER) {
    return {
      label: samples > 0 ? ('来自你的 ' + samples.toString() + ' 次记录') : '来自你的记录',
      color: '#2E7D32',
      bg: 'rgba(76,175,80,0.12)'
    } as SourceMeta;
  }
  if (kind === SOURCE_COMPOSITION) {
    return { label: '食物成分表', color: '#1F5C99', bg: 'rgba(33,150,243,0.12)' } as SourceMeta;
  }
  if (kind === SOURCE_GENERIC) {
    return { label: '通用做法', color: '#8A6D3B', bg: 'rgba(255,193,7,0.14)' } as SourceMeta;
  }
  return { label: '估算值', color: '#6B7280', bg: 'rgba(107,114,128,0.12)' } as SourceMeta;
}
