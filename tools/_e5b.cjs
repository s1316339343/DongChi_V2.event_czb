const fs = require('node:fs');
let n = 0;

function mustReplace(file, a, b, name) {
  let t = fs.readFileSync(file, 'utf8');
  if (!t.includes(a)) {
    console.error('❌ 未命中 ' + file.split('/').pop() + ' :: ' + name);
    process.exit(1);
  }
  fs.writeFileSync(file, t.replace(a, b), 'utf8');
  n++;
  console.log('  ' + file.split('/').pop() + ' : ' + name);
}

function addImport(file, importLine) {
  let t = fs.readFileSync(file, 'utf8');
  if (t.includes(importLine)) return;
  const idx = t.lastIndexOf('\nimport ');
  const lineEnd = t.indexOf('\n', idx + 1);
  t = t.slice(0, lineEnd + 1) + importLine + '\n' + t.slice(lineEnd + 1);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  ' + file.split('/').pop() + ' : 补 import');
}

const FAV = 'entry/src/main/ets/pages/Favorites.ets';
const REC = 'entry/src/main/ets/pages/DecisionRecords.ets';

// ==================== 收藏页 ====================
addImport(FAV, "import { BasicDataSource } from '../model/BasicDataSource';");

mustReplace(FAV, `  @State favorites: FavoriteDish[] = [];`,
`  @State favorites: FavoriteDish[] = [];
  /**
   * E5：LazyForEach 的数据源。
   * 为什么同时保留 @State favorites：页面里还有"是否为空""共 N 条"等判断，
   * 它们读数组更直接；数据源只负责让 List 逐项构建。
   */
  private favSource: BasicDataSource<FavoriteDish> = new BasicDataSource<FavoriteDish>();`,
'数据源成员');

mustReplace(FAV, `      this.favorites = await DbService.getAllFavorites(context);`,
`      this.favorites = await DbService.getAllFavorites(context);
      this.favSource.reload(this.favorites);`,
'加载后同步');

mustReplace(FAV, `        this.favorites = [];`,
`        this.favorites = [];
        this.favSource.reload([]);`,
'异常时同步');

mustReplace(FAV, `          Scroll() {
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
          // ForEach 会一次性构建全部卡片节点（屏上只显示 6 个，却建 200 个）；
          // LazyForEach 只建可见项，收藏数上千时首次渲染与内存占用差别明显。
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
'列表容器');

// ==================== 决策记录页 ====================
addImport(REC, "import { BasicDataSource } from '../model/BasicDataSource';");

mustReplace(REC, `  @State records: DecisionRecord[] = [];`,
`  @State records: DecisionRecord[] = [];
  /** E5：LazyForEach 数据源（与收藏页同口径） */
  private recSource: BasicDataSource<DecisionRecord> = new BasicDataSource<DecisionRecord>();`,
'数据源成员');

mustReplace(REC, `      this.records = records;`,
`      this.records = records;
      this.recSource.reload(records);`,
'加载后同步');

mustReplace(REC, `        this.records = [];`,
`        this.records = [];
        this.recSource.reload([]);`,
'异常时同步');

mustReplace(REC, `          Scroll() {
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
`          // E5：同收藏页，换成 List+LazyForEach（记录页更容易上千条）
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
'列表容器');

console.log('共 ' + n + ' 处');
