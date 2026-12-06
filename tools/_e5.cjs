const fs = require('node:fs');
let n = 0;

function patch(file, pairs) {
  let t = fs.readFileSync(file, 'utf8');
  let c = 0;
  for (const [a, b, name] of pairs) {
    if (!t.includes(a)) {
      console.error('❌ 未命中 ' + file.split('/').pop() + ' :: ' + name);
      process.exit(1);
    }
    t = t.replace(a, b);
    c++;
    n++;
  }
  fs.writeFileSync(file, t, 'utf8');
  console.log('  ' + file.split('/').pop() + ' : ' + c + ' 处');
}

// ==================== E5：收藏页 ====================
patch('entry/src/main/ets/pages/Favorites.ets', [
  // 1) import 与数据源
  [`import { PageHeader } from '../components/PageHeader';`,
   `import { PageHeader } from '../components/PageHeader';
import { BasicDataSource } from '../model/BasicDataSource';`,
   'import'],

  // 2) 数据源成员（放在 @State 组之后不好定位，挂在类开头第一个 @State 前）
  [`  @State favorites: FavoriteDish[] = [];`,
   `  @State favorites: FavoriteDish[] = [];
  /**
   * E5：LazyForEach 的数据源。
   * 为什么同时保留 @State favorites：页面里还有"共 N 条""是否为空"等判断，
   * 它们读数组更直接；数据源只管"给 List 逐项构建"。
   */
  private favSource: BasicDataSource<FavoriteDish> = new BasicDataSource<FavoriteDish>();`,
   '数据源'],

  // 3) 赋值后同步数据源
  [`      this.favorites = await DbService.getAllFavorites(context);`,
   `      this.favorites = await DbService.getAllFavorites(context);
      this.favSource.reload(this.favorites);`,
   '加载后同步'],
  [`        this.favorites = [];`,
   `        this.favorites = [];
        this.favSource.reload([]);`,
   '异常时同步'],

  // 4) Scroll+Column+ForEach → List+LazyForEach
  [`          Scroll() {
            Column() {
              ForEach(this.favorites, (dish: FavoriteDish, index: number) => {
                this.favoriteCard(dish, index)
              }, (dish: FavoriteDish, index: number) => (dish.id ?? index).toString())
            }
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 36 })
          }
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)`,
   `          // E5：Scroll+ForEach → List+LazyForEach。
          // ForEach 会一次性构建全部卡片节点；LazyForEach 只建可见项，
          // 收藏数上千时首次渲染与内存占用差别明显。
          List() {
            LazyForEach(this.favSource, (dish: FavoriteDish, index: number) => {
              ListItem() {
                this.favoriteCard(dish, index)
              }
            }, (dish: FavoriteDish, index: number) => (dish.id ?? index).toString())
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 36 })
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)`,
   '列表容器'],
]);

// ==================== E5：决策记录页 ====================
patch('entry/src/main/ets/pages/DecisionRecords.ets', [
  [`import { PageHeader } from '../components/PageHeader';`,
   `import { PageHeader } from '../components/PageHeader';
import { BasicDataSource } from '../model/BasicDataSource';`,
   'import'],

  [`  @State records: DecisionRecord[] = [];`,
   `  @State records: DecisionRecord[] = [];
  /** E5：LazyForEach 数据源（同收藏页口径） */
  private recSource: BasicDataSource<DecisionRecord> = new BasicDataSource<DecisionRecord>();`,
   '数据源'],

  [`      this.records = records;`,
   `      this.records = records;
      this.recSource.reload(records);`,
   '加载后同步'],
  [`        this.records = [];`,
   `        this.records = [];
        this.recSource.reload([]);`,
   '异常时同步'],

  [`          Scroll() {
            Column() {
              ForEach(this.records, (record: DecisionRecord, index: number) => {
                this.recordCard(record, index)
              }, (record: DecisionRecord, index: number) => (record.id ?? index).toString())
            }
            .width('100%')
  .padding({ left: 20, right: 20, bottom: 36 })
          }
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)`,
   `          // E5：同收藏页，换成 List+LazyForEach
          List() {
            LazyForEach(this.recSource, (record: DecisionRecord, index: number) => {
              ListItem() {
                this.recordCard(record, index)
              }
            }, (record: DecisionRecord, index: number) => (record.id ?? index).toString())
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 36 })
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)`,
   '列表容器'],
]);

console.log('共 ' + n + ' 处');
