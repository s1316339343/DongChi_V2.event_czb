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

// ============ 第二问：默认值 + 可跳过 + 忌口说明 ============
patch('entry/src/main/ets/pages/StepTwo.ets', [
  // ① 默认值（F-A 改动 1）
  [`  @State timeSelect: number = -1; // 0:10分钟 1:30分钟 2:1小时以上
  @State budgetSelect: number = -1; // 0:10元 1:20元 2:50元 3:不设限
  @State dietSelect: number[] = [];
  @State canProceed: boolean = false; // 时间+预算都选了才能下一步`,
   `  // F-A：预填默认值。可用性测试里 5/15 的被试卡在这一问（"没有忌口还用选吗""不想花钱怎么办"），
  // 根因是"什么都不选就无法进入下一步"，而不是选项本身难懂。
  // 默认给 30 分钟 + 预算不限：既覆盖最常见的情况，又不会因为默认收紧预算而误删候选。
  @State timeSelect: number = 1; // 0:10分钟 1:30分钟 2:1小时以上
  @State budgetSelect: number = 3; // 0:10元 1:20元 2:50元 3:不设限
  @State dietSelect: number[] = [];
  @State canProceed: boolean = true; // 有默认值 → 一进页面就能继续`,
   '默认值'],

  // ② 副标题旁说明默认值（改文案）
  [`          Text('选好条件，AI为你精准推荐 (可多选)')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
            .margin({ bottom: 24 })`,
   `          Text('已按常见情况预填：30 分钟、预算不限 — 直接下一步即可')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
            .margin({ bottom: 24 })`,
   '副标题'],

  // ③ 忌口区加一句"没有就留空"（F-A 改动 2 的一半）
  [`          // ❌ 忌口限制
          Text('❌ 忌口限制')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 12 })`,
   `          // ❌ 忌口限制
          Row() {
            Text('❌ 忌口限制')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text('  没有忌口就留空，不用选')
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
          .margin({ bottom: 12 })`,
   '忌口说明'],

  // ④ 增加"跳过这一步"入口（F-A 改动 2）
  [`      .enabled(this.canProceed)
      .onClick(() => {
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/StepThree',
          params: {
            category: this.category,
            time: this.timeSelect,
            budget: this.budgetSelect,
            diet: this.dietSelect
          }
        });
      })`,
   `      .enabled(this.canProceed)
      .onClick(() => {
        this.goNext(this.timeSelect, this.budgetSelect);
      })

      // F-A：给"我什么都不想选"的人一条明确出口，而不是让他以为必须逐项选完
      Text('不确定？跳过这一步（按时间、预算都不限处理）')
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 12 })
        .onClick(() => {
          this.goNext(-1, -1);
        })`,
   '跳过入口'],

  // ⑤ goNext 方法
  [`    isSelected(type: string, index: number): boolean {`,
   `    /** F-A：统一的跳转入口。time/budget 传 -1 表示"不限"，由服务层按无限制处理。 */
    goNext(time: number, budget: number): void {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/StepThree',
        params: {
          category: this.category,
          time: time,
          budget: budget,
          diet: this.dietSelect
        }
      });
    }

    isSelected(type: string, index: number): boolean {`,
   'goNext'],
]);

// ============ 第三问：食材说明（佐料算不算 + 只选原料） ============
patch('entry/src/main/ets/pages/StepThree.ets', [
  [`      Text('选一选你有的食材，AI将根据现有食材精准推荐')`,
   `      Text('只选食材（原料）—— 吃哪道菜由系统来挑')
        .fontSize(13)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 6 })
      Text('葱姜蒜、油盐酱醋也算食材（在「调味佐料」里）：有就选，没有就空着')
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 4 })
      Text('不选调料不会少推荐菜，只会让"家里全都有"的判断少一层依据')
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 2 })`,
   '食材说明'],
]);

console.log('共 ' + n + ' 处');
