import { common } from '@kit.AbilityKit';
import { getDishDetail } from '../service/DishDetailData';
import { DbService, DishActual } from '../service/DbService';
import { Logger } from '../service/Logger';
import { SourceMeta, sourceMeta, SOURCE_ESTIMATE, SOURCE_GENERIC, SOURCE_USER } from '../service/DataSourceTag';
import { dishNutrition, DishNutrition, nutritionTag } from '../service/NutritionBaseline';
import { DishDetailInfo } from '../service/DishTypes';

@Entry
@Component
struct DishDetail {
  @State dishName: string = '';
  @State dishIcon: string = '';
  @State dishReason: string = '';
  @State dishDifficulty: string = '';
  @State dishTime: string = '';
  @State dishCost: string = '';
  @State requiredIngredients: string[] = [];
  @State detail: DishDetailInfo | null = null;
  @State stepsExpanded: boolean = false;
  /** D5：用户回填输入 */
  @State actualCost: string = '';
  @State actualMinutes: string = '';
  /** D5：已有的实际记录（有则显示"来自你的 N 次记录"） */
  @State actual: DishActual | null = null;
  /** D6：营养结论与来源 */
  @State nutrition: DishNutrition | null = null;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params) {
      this.dishName = params['name'] as string || '';
      this.dishIcon = params['icon'] as string || '🍽️';
      this.dishReason = params['reason'] as string || '';
      this.dishDifficulty = params['difficulty'] as string || '';
      this.dishTime = params['time'] as string || '';
      this.dishCost = params['cost'] as string || '';
      const ingsStr = params['requiredIngredients'] as string || '[]';
      try {
        this.requiredIngredients = JSON.parse(ingsStr) as string[];
      } catch (_) {
        this.requiredIngredients = [];
      }
      // 从预置数据中查找详情
      this.detail = getDishDetail(this.dishName);
      if (this.detail) {
        this.stepsExpanded = true;
      }
      // D6：营养的分层结论（有成分表基准才标"成分表"，否则标"估算"）
      this.nutrition = dishNutrition(this.dishName, this.requiredIngredients);
      // D5：已有回填记录则直接显示，避免用户重复输入
      this.loadActual();
    }
  }

  /** D5：加载这道菜的历史回填 */
  async loadActual(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const hit: DishActual | null = await DbService.getDishActual(context, this.dishName);
      this.actual = hit;
      if (hit !== null) {
        this.actualCost = hit.cookCost.toString();
        this.actualMinutes = hit.cookMinutes.toString();
      }
    } catch (e) {
      Logger.warn('DishDetail: 读取实际记录失败 ' + (e instanceof Error ? e.message : JSON.stringify(e)));
    }
  }

  /** D5：保存回填，并把界面上的成本/耗时切到"来自你的记录" */
  async saveActual(): Promise<void> {
    const cost = Number(this.actualCost);
    const minutes = Number(this.actualMinutes);
    if (isNaN(cost) || cost < 0 || isNaN(minutes) || minutes <= 0) {
      this.toast('请填写有效金额与分钟数');
      return;
    }
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      await DbService.saveDishActual(context, this.dishName, cost, Math.round(minutes));
      await this.loadActual();
      this.getUIContext().getPromptAction().showToast({
        message: '已记录：' + cost.toString() + ' 元 / ' + Math.round(minutes).toString() + ' 分钟'
      });
    } catch (e) {
      Logger.error('DishDetail: 保存实际记录失败 ' + (e instanceof Error ? e.message : JSON.stringify(e)));
      this.toast('保存失败，请稍后再试');
    }
  }

  /**
   * E8：统一 toast 入口。
   * showToast 本身可能抛异常（无 UI 上下文时），直接调用会触发
   * "Function may throw exceptions" 告警；包一层既消告警也避免真实崩溃。
   */
  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (e) {
      Logger.warn('DishDetail: toast 失败 ' + (e instanceof Error ? e.message : JSON.stringify(e)));
    }
  }

  /** D7：成本角标（有回填则"来自你的记录"，否则"估算值"） */
  costTag(): SourceMeta {
    if (this.actual !== null) {
      return sourceMeta(SOURCE_USER, this.actual.samples);
    }
    return sourceMeta(SOURCE_ESTIMATE, 0);
  }

  /** D7：步骤角标（模板步骤 = 通用做法） */
  stepTag(): SourceMeta {
    return sourceMeta(SOURCE_GENERIC, 0);
  }

  /**
   * 元信息文本（难度/时间/成本），成本缺失（cost 为 "-" 或 null 等）时不显示成本段
   */
  metaText(): string {
    let s = this.dishDifficulty + '  ' + this.dishTime;
    if (this.dishCost !== '' && this.dishCost !== '-' && this.dishCost.toLowerCase() !== 'null') {
      s += '  ～' + this.dishCost;
    }
    return s;
  }

  build() {
    Column() {
      // 顶部返回栏
      // 头部：顶部留 40vp 避开状态栏（实测必需，否则被状态栏压住）
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
          .width(64)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })
        Column() {
          Text('菜品详情')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        Text('  ')
          .fontSize(15)
          .width(64)
      }
      .width('100%')
      .margin({ top: 40, bottom: 8 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column() {
          // ===== 菜品头部 =====
          Row() {
            Text(this.dishIcon)
              .fontSize(64)
              .margin({ right: 16 })

            Column() {
              Text(this.dishName)
                .fontSize(28)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))

              if (this.dishReason.length > 0) {
                Text('💡 ' + this.dishReason)
                  .fontSize(13)
                  .fontColor($r('app.color.state_warning'))
                  .margin({ top: 4 })
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }

              Text(this.metaText())
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .margin({ top: 6 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.card_bg'))
          .borderRadius(16)
          .margin({ bottom: 16 })

          // ===== 食材清单 =====
          if (this.requiredIngredients.length > 0) {
            Column() {
              Row() {
                Text('🥬 所需食材')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                Text('(' + this.requiredIngredients.length + '种)')
                  .fontSize(13)
                  .fontColor($r('app.color.text_light'))
                  .margin({ left: 8 })
              }
              .margin({ bottom: 12 })

              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.requiredIngredients, (ing: string) => {
                  Text(ing)
                    .fontSize(14)
                    .fontColor($r('app.color.text_primary'))
                    .padding({ top: 6, bottom: 6, left: 14, right: 14 })
                    .backgroundColor($r('app.color.surface_muted'))
                    .borderRadius(16)
                    .margin({ right: 8, bottom: 8 })
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)
            .margin({ bottom: 16 })
          }

          // ===== 步骤 =====
          if (this.detail) {
            Column() {
              Row() {
                Text('📝 烹饪步骤')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)

                Text('（通用做法）')
                  .fontSize(12)
                  .fontColor($r('app.color.text_light'))
                  .margin({ left: 6 })

                Text(this.stepsExpanded ? '收起' : '展开')
                  .fontSize(13)
                  .fontColor($r('app.color.app_primary'))
                  .margin({ left: 12 })
                  .onClick(() => {
                    this.stepsExpanded = !this.stepsExpanded;
                  })
              }
              .margin({ bottom: 12 })

              if (this.stepsExpanded) {
                Column() {
                  ForEach(this.detail.steps, (step: string, index: number) => {
                    Row() {
                      // 步骤编号
                      Text('' + (index + 1))
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Color.White)
                        .width(26)
                        .height(26)
                        .textAlign(TextAlign.Center)
                        .backgroundColor($r('app.color.app_primary'))
                        .borderRadius(13)

                      Text(step)
                        .fontSize(15)
                        .fontColor($r('app.color.text_primary'))
                        .margin({ left: 12 })
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .padding({ top: 8, bottom: 8 })
                    .alignItems(VerticalAlign.Center)
                  })
                }
              }
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)
            .margin({ bottom: 16 })
          } else {
            Column() {
              Row() {
                Text('📝 烹饪步骤')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
              }
              .margin({ bottom: 12 })

              Text('暂无详细步骤数据')
                .fontSize(14)
                .fontColor($r('app.color.text_light'))
                .margin({ top: 8, bottom: 8 })
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)
            .margin({ bottom: 16 })
          }

          // ===== D5：回填实际花费与耗时 =====
          Column() {
            Row() {
              Text('✍️ 这道菜你实际花了多少？')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
              Blank()
              Text(this.costTag().label)
                .fontSize(10)
                .fontColor(this.costTag().color)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(this.costTag().bg)
                .borderRadius(10)
            }
            .width('100%')
            .margin({ bottom: 4 })

            Text('填过一次，之后推荐里的"自做成本/耗时"就用你的真实数据，并标注来源')
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
              .margin({ bottom: 12 })

            Row() {
              TextInput({ placeholder: '金额（元）', text: this.actualCost })
                .layoutWeight(1)
                .height(44)
                .fontSize(14)
                .type(InputType.Number)
                .backgroundColor($r('app.color.surface_alt'))
                .borderRadius(22)
                .padding({ left: 14, right: 14 })
                .onChange((v: string) => {
                  this.actualCost = v;
                })

              TextInput({ placeholder: '耗时（分钟）', text: this.actualMinutes })
                .layoutWeight(1)
                .height(44)
                .fontSize(14)
                .type(InputType.Number)
                .backgroundColor($r('app.color.surface_alt'))
                .borderRadius(22)
                .padding({ left: 14, right: 14 })
                .margin({ left: 8 })
                .onChange((v: string) => {
                  this.actualMinutes = v;
                })
            }
            .width('100%')
            .margin({ bottom: 10 })

            Button() {
              Text(this.actual === null ? '记录实际花费' : '再记一次（取平均）')
                .fontSize(14)
                .fontColor(Color.White)
            }
            .width('100%')
            .height(44)
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(22)
            .onClick(() => {
              this.saveActual();
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(16)
          .backgroundColor($r('app.color.card_bg'))
          .borderRadius(16)
          .margin({ bottom: 16 })

          // ===== 营养估算 =====
          if (this.detail && this.detail.nutrition) {
            Column() {
              Row() {
                Text('⚡ 营养估算')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
                Text(this.nutrition !== null ? '' : '（每份估算值·仅供参考）')
                  .fontSize(12)
                  .fontColor($r('app.color.text_light'))
                  .margin({ left: 8 })
                Blank()
                if (this.nutrition !== null) {
                  Text(nutritionTag(this.nutrition).label)
                    .fontSize(10)
                    .fontColor(nutritionTag(this.nutrition).color)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .backgroundColor(nutritionTag(this.nutrition).bg)
                    .borderRadius(10)
                }
              }
              .margin({ bottom: 16 })

              // 营养卡片网格
              Row() {
                // 热量
                this.nutritionCard('🔥', '热量', this.detail.nutrition.calories, $r('app.color.app_primary'))
                // 蛋白质
                this.nutritionCard('🥩', '蛋白质', this.detail.nutrition.protein, $r('app.color.state_success'))
              }
              .width('100%')
              .margin({ bottom: 8 })

              Row() {
                // 脂肪
                this.nutritionCard('🧈', '脂肪', this.detail.nutrition.fat, '#FF9800')
                // 碳水
                this.nutritionCard('🌾', '碳水', this.detail.nutrition.carbs, '#2196F3')
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)
            .margin({ bottom: 16 })
          } else {
            Column() {
              Row() {
                Text('⚡ 营养估算')
                  .fontSize(18)
                  .fontWeight(FontWeight.Bold)
              }
              .margin({ bottom: 12 })

              Text('暂无营养数据')
                .fontSize(14)
                .fontColor($r('app.color.text_light'))
                .margin({ top: 8, bottom: 8 })
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.card_bg'))
            .borderRadius(16)
            .margin({ bottom: 16 })
          }

        }
        .width('100%')
.padding({ left: 16, right: 16, bottom: 64 })
      }
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  nutritionCard(icon: string, label: string, value: string, color: ResourceColor) {
    Column() {
      Text(icon)
        .fontSize(28)
        .margin({ bottom: 6 })
      Text(label)
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ bottom: 4 })
      Text(value)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(color)
        .textAlign(TextAlign.Center)
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding(12)
    .backgroundColor($r('app.color.surface_soft'))
    .borderRadius(12)
    .margin({ left: 4, right: 4 })
    .alignItems(HorizontalAlign.Center)
  }
}
