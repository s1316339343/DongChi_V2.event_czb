const fs = require('node:fs');
let n = 0;

function must(file, a, b, name) {
  let t = fs.readFileSync(file, 'utf8');
  if (!t.includes(a)) {
    console.error('❌ 未命中 ' + file.split('/').pop() + ' :: ' + name);
    process.exit(1);
  }
  fs.writeFileSync(file, t.replace(a, b), 'utf8');
  n++;
  console.log('  ' + file.split('/').pop() + ' : ' + name);
}

const PAGE = 'entry/src/main/ets/pages/Recommend.ets';

// 1) import 工具层类型
must(PAGE,
`import { RecommendService, RecommendStage } from '../service/RecommendService';`,
`import { RecommendService, RecommendStage } from '../service/RecommendService';
import { OrchestrationResult } from '../service/ToolOrchestrator';
import { ToolTrace } from '../service/ToolRegistry';`,
'import 工具层');

// 2) 状态：工具轨迹 + 降级标记
must(PAGE,
`  /** F6：「为什么是这 3 道」漏斗数据（拆成原始字段，避免 build 里做对象判空） */`,
`  /** C7：工具调用轨迹（逐条上屏） */
  @State toolTraces: ToolTrace[] = [];
  /** C6：工具层是否发生过降级（有则显示提示，不静默） */
  @State toolsDegraded: boolean = false;
  /** F6：「为什么是这 3 道」漏斗数据（拆成原始字段，避免 build 里做对象判空） */`,
'状态字段');

// 3) 每次刷新时清空
must(PAGE,
`    this.aiEvents = [];
    this.showRawStream = false;`,
`    this.aiEvents = [];
    this.toolTraces = [];
    this.toolsDegraded = false;
    this.showRawStream = false;`,
'刷新时清空');

// 4) 结果落地后跑一次工具编排（异步，不阻塞结果）
must(PAGE,
`      this.dishes = result.dishes.map(ai => Dish.fromAiDish(ai));
      this.applyExplain(result.explain);`,
`      this.dishes = result.dishes.map(ai => Dish.fromAiDish(ai));
      this.applyExplain(result.explain);
      this.runToolTraces();`,
'触发工具编排');

// 5) 方法：跑编排并把轨迹转为事件
must(PAGE,
`  /** F1：阶段前缀（① 检索 / ② 重排 / ③ 校验 / ⚠ 降级） */`,
`  /**
   * C5–C7：跑一遍确定性工具编排，把轨迹接到事件流里。
   *
   * 为什么放在结果之后、且不 await：工具（读冰箱、查历史）会碰数据库，
   * 不该让用户为了看 3 道菜去等它。所以结果先出，轨迹随后补上。
   */
  async runToolTraces(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const res: OrchestrationResult = await RecommendService.runToolPass(
        context, this.category, this.time, this.budget, this.diet,
        this.ingredients, this.hasNoIngredients, this.priorityActive);
      this.toolTraces = res.traces;
      this.toolsDegraded = res.degraded;
      // C7：每条工具结论进人话事件流
      for (const t of res.traces) {
        this.pushEvent((t.ok ? '⑤ ' : '⚠️ ') + t.label);
      }
      if (res.degraded) {
        this.pushEvent('⚠️ ' + res.summary);
      }
    } catch (e) {
      // 工具层整体失败也不能静默：记一条可见的失败轨迹
      this.toolsDegraded = true;
      const msg: string = e instanceof Error ? e.message : JSON.stringify(e);
      Logger.error('工具编排失败：' + msg);
      this.pushEvent('⚠️ 工具编排不可用，已按本地规则给出结果');
    }
  }

  /** F1：阶段前缀（① 检索 / ② 重排 / ③ 校验 / ⚠ 降级） */`,
'runToolTraces 方法');

// 6) 渲染：工具轨迹面板（放在 F6 面板之前）
must(PAGE,
`      // ===== F6：为什么是这 3 道（漏斗，与复现台同口径） =====`,
`      // ===== C7：工具调用轨迹 =====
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

      // ===== F6：为什么是这 3 道（漏斗，与复现台同口径） =====`,
'工具轨迹面板');

console.log('共 ' + n + ' 处');
