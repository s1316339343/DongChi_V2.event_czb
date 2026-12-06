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

// ==================== F2-1 收藏页：骨架屏 + 引导动作 ====================
patch('entry/src/main/ets/pages/Favorites.ets', [
  [`        if (this.isLoading) {
          // 加载中
          Column() {
            LoadingProgress()
              .width(48)
              .height(48)
              .color($r('app.color.app_primary'))
              .margin({ bottom: 16 })

            Text('加载中...')
              .fontSize(15)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .height('70%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.favorites.length === 0) {`,
   `        if (this.isLoading) {
          // F2：骨架屏替代菊花。菊花只说"在转"，骨架屏能告诉用户"很快会有几行卡片"，
          // 感知等待时间更短（这是加载态设计的常规结论，也是任务测试里"不知道在等什么"的直接回应）。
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
          .opacity(0.7)
        } else if (this.favorites.length === 0) {`,
   '骨架屏'],

  [`            Text('在推荐结果中点击 ♥ 即可收藏菜品')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))`,
   `            Text('在推荐结果中点击 ♥ 即可收藏菜品')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))
              .margin({ bottom: 20 })

            // F2：空态必须给一个"下一步做什么"，否则这一页就是死路
            Button() {
              Text('去做一次推荐 →')
                .fontSize(15)
                .fontColor(Color.White)
            }
            .height(44)
            .padding({ left: 24, right: 24 })
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(22)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
            })`,
   '引导动作'],
]);

// ==================== F2-2 决策记录页：骨架屏 + 引导动作 ====================
patch('entry/src/main/ets/pages/DecisionRecords.ets', [
  [`        if (this.isLoading) {
          // 加载中
          Column() {
            LoadingProgress()
              .width(48)
              .height(48)
              .color($r('app.color.app_primary'))
              .margin({ bottom: 16 })

            Text('加载中...')
              .fontSize(15)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .height('70%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.records.length === 0) {`,
   `        if (this.isLoading) {
          // F2：骨架屏（同收藏页口径）
          Column() {
            ForEach([0, 1, 2], (row: number) => {
              Column() {
                Row() {
                  Column()
                    .width(90)
                    .height(12)
                    .borderRadius(6)
                    .backgroundColor($r('app.color.surface_alt'))
                  Blank()
                  Column()
                    .width(50)
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor($r('app.color.surface_alt'))
                }
                .width('100%')
                Row() {
                  Column()
                    .width('55%')
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor($r('app.color.surface_alt'))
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
          .opacity(0.7)
        } else if (this.records.length === 0) {`,
   '骨架屏'],

  [`            Text('完成一次决策后，记录会显示在这里')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))`,
   `            Text('完成一次决策后，记录会显示在这里')
              .fontSize(14)
              .fontColor($r('app.color.text_light'))
              .margin({ bottom: 20 })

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
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
            })`,
   '引导动作'],
]);

// ==================== F2-3 冰箱页：骨架屏（空态已有"添加冰箱"按钮，引导动作已具备）====================
patch('entry/src/main/ets/pages/FridgePage.ets', [
  [`        if (this.isLoading) {
          // 加载中
          Column() {
            LoadingProgress()
              .width(48)
              .height(48)
              .color($r('app.color.app_primary'))
              .margin({ bottom: 16 })
            Text('加载中...')
              .fontSize(15)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .height('70%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.fridges.length === 0 && !FridgeState.triggerMode) {`,
   `        if (this.isLoading) {
          // F2：骨架屏（同收藏页口径）。
          // 本页的空态已有「添加冰箱」按钮，引导动作不缺，所以这里只替换加载态。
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
                  Column().width('25%').height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt')).margin({ left: 8 })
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
          .opacity(0.7)
        } else if (this.fridges.length === 0 && !FridgeState.triggerMode) {`,
   '骨架屏'],
]);

console.log('共 ' + n + ' 处');
