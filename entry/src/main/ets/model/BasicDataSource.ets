/**
 * BasicDataSource — LazyForEach 用的最小数据源（E5）
 *
 * 为什么需要它
 * -----------
 * `ForEach` 会**一次性构建全部子组件**：收藏页 200 条就得建 200 个卡片节点，
 * 即使屏幕只显示 6 个。列表越长，首次渲染与内存占用越差。
 * `LazyForEach` 只构建可见项，但它要求一个 IDataSource 实现——ArkUI 不提供现成的。
 *
 * 为什么是"最小实现"而不是通用框架
 * -----------------------------
 * 只做三件事：给总数、按下标给数据、数据变了通知刷新。
 * 不做局部刷新（onDataChange / onDataAdd 等）：调用方一次 reload 全量替换即可，
 * 教学成本低、出错面小。真需要增量刷新时再补，不为假想需求付复杂度。
 */
export class BasicDataSource<T> implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private items: T[] = [];

  /** 当前条数（LazyForEach 据此决定还能不能继续构建） */
  totalCount(): number {
    return this.items.length;
  }

  /** 按下标取数据（只在构建可见项时被调用） */
  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  /** 全量替换并通知刷新（数据加载完调用一次即可） */
  reload(items: T[]): void {
    this.items = items;
    for (const l of this.listeners) {
      l.onDataReloaded();
    }
  }

  /** 只读快照（供需要遍历的场景，避免调用方直接摸内部数组） */
  snapshot(): T[] {
    return this.items.slice();
  }
}
