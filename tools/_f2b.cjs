const fs = require('node:fs');
let n = 0;

/** 用正则把「if (this.isLoading) { ... } else if (条件) {」里的加载块整体换掉 */
function replaceLoadingBlock(file, nextCondRegexSrc, newLoadingBody, name) {
  let t = fs.readFileSync(file, 'utf8');
  const re = new RegExp(
    '(if \\(this\\.isLoading\\) \\{\\n)([\\s\\S]*?)(\\n\\s*\\} else if \\(' + nextCondRegexSrc + '\\))'
  );
  if (!re.test(t)) {
    console.error('❌ 未命中 ' + file.split('/').pop() + ' :: ' + name);
    process.exit(1);
  }
  t = t.replace(re, (m, head, body, tail) => head + newLoadingBody + tail);
  fs.writeFileSync(file, t, 'utf8');
  n++;
  console.log('  ' + file.split('/').pop() + ' : 加载块已替换（' + name + '）');
}

// 通用骨架：三行卡片
const skeleton3 = `          // F2：骨架屏替代菊花。菊花只说"在转"，骨架屏告诉用户"很快会有几行卡片"，
          // 感知等待更短；也直接回应任务测试里"不知道在等什么"的反馈。
          Column() {
            ForEach([0, 1, 2], (row: number) => {
              Row() {
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .backgroundColor($r('app.color.surface_alt'))
                Column() {
                  Column()
                    .width('70%')
                    .height(12)
                    .borderRadius(6)
                    .backgroundColor($r('app.color.surface_alt'))
                    .margin({ bottom: 8 })
                  Column()
                    .width('45%')
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor($r('app.color.surface_alt'))
                }
                .alignItems(HorizontalAlign.Start)
                .margin({ left: 12 })
                .layoutWeight(1)
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.card_bg'))
              .borderRadius(14)
              .margin({ bottom: 12 })
            }, (row: number) => row.toString())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
          .opacity(0.7)`;

const skeleton2 = `          // F2：骨架屏（与收藏页同口径）；本页空态已有「添加冰箱」按钮，引导动作不缺。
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
                  Column().width('30%').height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt'))
                  Column().width(60).height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt')).margin({ left: 8 })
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

replaceLoadingBlock('entry/src/main/ets/pages/Favorites.ets', 'this\\.favorites\\.length === 0', skeleton3, '收藏页');
replaceLoadingBlock('entry/src/main/ets/pages/DecisionRecords.ets', 'this\\.records\\.length === 0', skeleton3, '记录页');
replaceLoadingBlock('entry/src/main/ets/pages/FridgePage.ets', 'this\\.fridges\\.length === 0', skeleton2, '冰箱页');

// ==================== 空态引导动作（F2）====================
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
