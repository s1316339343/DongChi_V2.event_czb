const fs = require('node:fs');
let n = 0;

// ---------- 冰箱页骨架屏（条件里带 && ，单独处理）----------
{
  const file = 'entry/src/main/ets/pages/FridgePage.ets';
  let t = fs.readFileSync(file, 'utf8');
  const re = /(if \(this\.isLoading\) \{\n)([\s\S]*?)(\n\s*\} else if \(this\.fridges\.length === 0)/;
  if (!re.test(t)) {
    console.error('❌ 未命中 FridgePage 加载块');
    process.exit(1);
  }
  const skeleton = `          // F2：骨架屏（与收藏页同口径）。本页空态已有「添加冰箱」按钮，引导动作不缺，只换加载态。
          Column() {
            ForEach([0, 1], (row: number) => {
              Column() {
                Row() {
                  Column()
                    .width(28)
                    .height(28)
                    .borderRadius(8)
                    .backgroundColor($r('app.color.surface_alt'))
                  Column()
                    .width(80)
                    .height(12)
                    .borderRadius(6)
                    .backgroundColor($r('app.color.surface_alt'))
                    .margin({ left: 10 })
                }
                .width('100%')
                Row() {
                  Column().width(72).height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt'))
                  Column().width(56).height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt')).margin({ left: 8 })
                }
                .width('100%')
                .margin({ top: 10 })
              }
              .width('100%')
              .padding(16)
              .backgroundColor($r('app.color.card_bg'))
              .borderRadius(14)
              .margin({ bottom: 12 })
            }, (row: number) => row.toString())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
          .opacity(0.7)`;
  t = t.replace(re, (m, head, body, tail) => head + skeleton + tail);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  FridgePage.ets : 骨架屏');
}

// ---------- 空态引导动作 ----------
function appendAfter(file, anchor, addition, name) {
  let t = fs.readFileSync(file, 'utf8');
  if (!t.includes(anchor)) {
    console.error('❌ 未命中 ' + file.split('/').pop() + ' :: ' + name);
    process.exit(1);
  }
  t = t.replace(anchor, anchor + addition);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  ' + file.split('/').pop() + ' : ' + name);
}

appendAfter('entry/src/main/ets/pages/Favorites.ets',
`            Text('在推荐结果中点击 ♥ 即可收藏菜品')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))`,
`
            // F2：空态必须给一个「下一步做什么」，否则这一页就是死路
            Button() {
              Text('去做一次推荐 →')
                .fontSize(15)
                .fontColor(Color.White)
            }
            .height(44)
            .padding({ left: 24, right: 24 })
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(22)
            .margin({ top: 20 })
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
            })`,
'空态引导动作');

appendAfter('entry/src/main/ets/pages/DecisionRecords.ets',
`            Text('完成一次决策后，记录会显示在这里')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))`,
`
            // F2：空态给出口
            Button() {
              Text('去做一次推荐 →')
                .fontSize(15)
                .fontColor(Color.White)
            }
            .height(44)
            .padding({ left: 24, right: 24 })
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(22)
            .margin({ top: 20 })
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
            })`,
'空态引导动作');

console.log('共 ' + n + ' 处');
