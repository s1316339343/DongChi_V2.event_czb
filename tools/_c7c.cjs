const fs = require('node:fs');
let n = 0;
const PAGE = 'entry/src/main/ets/pages/Recommend.ets';

function mustRe(re, replacer, name) {
  let t = fs.readFileSync(PAGE, 'utf8');
  if (!re.test(t)) {
    console.error('❌ 未命中 ' + name);
    process.exit(1);
  }
  fs.writeFileSync(PAGE, t.replace(re, replacer), 'utf8');
  n++;
  console.log('  Recommend.ets : ' + name);
}

// 4) 结果落地后触发工具编排（正则，不依赖缩进）
mustRe(/(this\.dishes = result\.dishes\.map\(ai => Dish\.fromAiDish\(ai\)\);\n)(\s*)(this\.applyExplain\(result\.explain\);)/,
  (m, a, ws, c) => a + ws + c + '\n' + ws + 'this.runToolTraces();',
  '触发工具编排');

// 5) runToolTraces 方法
mustRe(/(  \/\*\* F1：阶段前缀（① 检索 \/ ② 重排 \/ ③ 校验 \/ ⚠ 降级） \*\/)/,
`  /**
   * C5–C7：跑一遍确定性工具编排，把轨迹接到事件流里。
   *
   * 为什么不 await 在结果路径上：读冰箱与查历史都要碰数据库，
   * 用户不该为了看 3 道菜去等它们。结果先出，轨迹随后补。
   */
  async runToolTraces(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const res: OrchestrationResult = await RecommendService.runToolPass(
        context, this.category, this.time, this.budget, this.diet,
        this.ingredients, this.hasNoIngredients, this.priorityActive);
      this.toolTraces = res.traces;
      this.toolsDegraded = res.degraded;
      for (const t of res.traces) {
        this.pushEvent((t.ok ? '⑤ ' : '⚠️ ') + t.label);
      }
      if (res.degraded) {
        this.pushEvent('⚠️ ' + res.summary);
      }
    } catch (e) {
      // 工具层整体失败也不能静默
      this.toolsDegraded = true;
      const msg: string = e instanceof Error ? e.message : JSON.stringify(e);
      Logger.error('工具编排失败：' + msg);
      this.pushEvent('⚠️ 工具编排不可用，已按本地规则给出结果');
    }
  }

$1`,
  'runToolTraces 方法');

// 6) 渲染面板
mustRe(/(\/\/ ===== F6：为什么是这 3 道（漏斗，与复现台同口径） =====)/,
`// ===== C7：工具调用轨迹 =====
      if (!this.isLoading && this.toolTraces.length > 0) {
        Column() {
          Row() {
            Text('🧰 工具调用')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text(this.toolsDegraded ? '部分降级' : '全部成功')
              .fontSize(10)
              .fontColor(this.toolsDegraded ? '#B8860B' : '#2E7D32')
          }
          .width('100%')
          .margin({ bottom: 6 })

          ForEach(this.toolTraces, (t: ToolTrace) => {
            Row() {
              Text(t.ok ? '✓' : '✕')
                .fontSize(11)
                .fontColor(t.ok ? '#2E7D32' : '#B8860B')
                .width(14)
              Text(t.tool)
                .fontSize(10)
                .fontColor($r('app.color.text_light'))
                .width(88)
              Text(t.label)
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
                .layoutWeight(1)
              Text(t.ms.toString() + 'ms')
                .fontSize(9)
                .fontColor($r('app.color.text_light'))
            }
            .width('100%')
            .margin({ bottom: 4 })
          }, (t: ToolTrace) => t.tool + t.ms.toString())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .backgroundColor($r('app.color.card_bg'))
        .borderRadius(12)
        .margin({ left: 16, right: 16, bottom: 12 })
      }

      $1`,
  '工具轨迹面板');

console.log('共 ' + n + ' 处');
