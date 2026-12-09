const fs = require('node:fs');
let n = 0;
const F = 'entry/src/main/ets/pages/StepTwo.ets';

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

patch(F, [
  // ---------- P1-a：预算 4 个标签一行放不下 → 改两行（2+2），并把跳过入口上移 ----------
  [`          Row() {
            ForEach(BUDGET_LABELS, (label: string, index: number) => {
              this.tagButton(label, index, 'budget')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 24 })`,
   `          // S1 走查发现：「不设限」第四个标签被右侧裁出屏幕，用户看不到默认值恰是"不设限"。
          // 改成 2+2 两行，与忌口区一致。
          Row() {
            ForEach(BUDGET_LABELS.slice(0, 2), (label: string, index: number) => {
              this.tagButton(label, index, 'budget')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 8 })

          Row() {
            ForEach(BUDGET_LABELS.slice(2, 4), (label: string, index: number) => {
              this.tagButton(label, index + 2, 'budget')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 24 })`,
   'P1-a 预算标签换行'],

  // ---------- P1-b：跳过入口被按钮挤到屏幕外 → 上移到按钮上方 ----------
  [`        // 下一步按钮
        Button() {
          Text(this.canProceed ? '下一步：看看有什么食材 →' : '请先选择时间与预算')`,
   `        // S1 走查发现：这个入口原本放在"下一步"按钮下方，被按钮的下外边距与底部安全区挤出屏幕，
        // 用户根本看不到——等于 F-A 加的"跳过"白做了。现在上移到按钮**上方**，并做成可点的胶囊。
        Row() {
          Text('不确定？跳过这一步（按时间、预算都不限处理）')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .backgroundColor($r('app.color.surface_alt'))
            .borderRadius(16)
            .onClick(() => {
              this.goNext(-1, -1);
            })
        }
        .margin({ bottom: 14 })
        .opacity(this.showContent ? 1 : 0)

        // 下一步按钮
        Button() {
          Text(this.canProceed ? '下一步：看看有什么食材 →' : '请先选择时间与预算')`,
   'P1-b 跳过入口上移'],

  // 删掉原来在按钮下方的那段
  [`
        // F-A：给"我什么都不想选"的人一条明确出口，而不是让他以为必须逐项选完
        Text('不确定？跳过这一步（按时间、预算都不限处理）')
          .fontSize(12)
          .fontColor($r('app.color.text_light'))
          .margin({ top: 12 })
          .onClick(() => {
            this.goNext(-1, -1);
          })
`, `
`, 'P1-b 删除旧入口'],
]);

// ---------- P2：工具轨迹文案与漏斗冲突（"筛出 3 道候选" vs "候选 12 道"） ----------
patch('entry/src/main/ets/service/ToolRegistry.ets', [
  [`    if (n === 0) {
      return { ok: false, label: '没有找到符合条件的菜', detail: '候选为空，需要放宽条件' } as ToolResult;
    }
    return {
      ok: true,
      label: '筛出 ' + n.toString() + ' 道候选菜',
      detail: '忌口与预算已硬过滤'
    } as ToolResult;`,
   `    if (n === 0) {
      return { ok: false, label: '没有找到符合条件的菜', detail: '候选为空，需要放宽条件' } as ToolResult;
    }
    // S1 走查发现：这里原本写"筛出 N 道候选菜"，与结果页漏斗的"送进模型的候选 12 道"用词冲突，
    // 用户会以为两处数字打架。候选是检索层的概念（12 道），这里说的是最终展示（3 道）。
    return {
      ok: true,
      label: '最终展示 ' + n.toString() + ' 道菜',
      detail: '检索层候选数见「为什么是这 3 道」漏斗'
    } as ToolResult;`,
   'P2 文案消歧'],
]);

console.log('共 ' + n + ' 处');
