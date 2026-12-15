import { CATEGORY_NAMES, TIME_LABELS, BUDGET_LABELS, DIET_LABELS } from '../service/DishTypes';
import { Logger } from '../service/Logger';

@Entry
@Component
struct StepTwo {
  // 接收第一问的选择
  @State category: number = 0;

  // 限制条件选择
  // F-A：预填默认值。可用性测试里 5/15 的被试卡在这一问（原话："没有忌口还用选吗""不想花钱怎么办"），
  // 根因不是选项难懂，而是"什么都不选就无法进入下一步"。
  // 默认给 30 分钟 + 预算不限：覆盖最常见情况，也不会因为默认收紧预算而误删候选。
  @State timeSelect: number = 1; // 0:10分钟 1:30分钟 2:1小时以上
  @State budgetSelect: number = 3; // 0:10元 1:20元 2:50元 3:不设限
  @State dietSelect: number[] = [];
  @State canProceed: boolean = true; // 有默认值 → 一进页面就能继续

  @State showContent: boolean = false;

  categories: string[] = CATEGORY_NAMES;

  aboutToAppear(): void {
    // 获取参数
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params && params['category'] !== undefined) {
      this.category = params['category'] as number;
    }

    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  build() {
    Column() {
      // 顶部进度条 + 返回按钮
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor($r('app.color.text_primary'))
          .width(72)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

        Column() {
          Row() {
            this.stepDot(0, true)
            this.stepLine(true)
            this.stepDot(1, true)
            this.stepLine(false)
            this.stepDot(2, false)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        Text('  ')
          .fontSize(15)
          .width(72)
      }
      .width('100%')
      .margin({ top: 40, bottom: 20 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column() {
          // 标题
          Text('第二问')
            .fontSize(14)
            .fontColor($r('app.color.app_primary'))
            .fontWeight(FontWeight.Medium)
            .letterSpacing(4)
            .margin({ bottom: 8 })

          Text('今天的"限制条件"是什么？')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .margin({ bottom: 4 })

          Text('已按常见情况预填：30 分钟、预算不限 — 直接下一步即可')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
            .margin({ bottom: 24 })

          // 已选口味提示
          Row() {
            Text('已选：' + this.categories[this.category])
              .fontSize(13)
              .fontColor($r('app.color.app_primary'))
            Text('  可随时返回修改')
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
          }
          .margin({ bottom: 24 })

          // ⏰ 时间限制
          Text('⏰ 时间限制')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 12 })

          Row() {
            ForEach(TIME_LABELS, (label: string, index: number) => {
              this.tagButton(label, index, 'time')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 24 })

          // 💰 预算限制
          Text('💰 预算限制')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
            .margin({ bottom: 12 })

          // S1 走查：4 个标签一行放不下，「不设限」被右侧裁出屏幕 —— 而默认值恰恰是"不设限"，
          // 用户看不到它会以为"我没选预算"。改成 2+2 两行，与忌口区一致。
          // 第二行必须传 index+2：tagButton 用 index 驱动选中态，否则点"50 元以内"会选中"10 元以内"。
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
          .margin({ bottom: 24 })

          // ❌ 忌口限制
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
          .margin({ bottom: 12 })

          Row() {
            ForEach(DIET_LABELS.slice(0, 2), (label: string, index: number) => {
              this.tagButton(label, index, 'diet')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 8 })

          Row() {
            ForEach(DIET_LABELS.slice(2, 4), (label: string, index: number) => {
              this.tagButton(label, index + 2, 'diet')
            }, (label: string) => label)
          }
          .width('100%')
          .margin({ bottom: 32 })
        }
        .width('100%')
        .padding({ left: 24, right: 24 })
      }
      .edgeEffect(EdgeEffect.Spring)
      .height('75%')

      Blank()

      // S1 走查发现：跳过入口原本放在按钮下方，被按钮的外边距与底部安全区挤出屏幕，
      // 用户根本看不到——等于 F-A 加的"跳过"白做了。现在上移到按钮上方，并做成可点的胶囊。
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
        Text(this.canProceed ? '下一步：看看有什么食材 →' : '请先选择时间与预算')
          .fontSize(this.canProceed ? 16 : 14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
      }
      .width('80%')
      .height(52)
      .backgroundColor(this.canProceed ? $r('app.color.app_primary') : $r('app.color.btn_disabled_bg'))
      .borderRadius(26)
      .margin({ bottom: 56 })
      .opacity(this.showContent ? 1 : 0)
      .enabled(this.canProceed)
      .onClick(() => {
        this.goNext(this.timeSelect, this.budgetSelect);
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  stepDot(index: number, active: boolean) {
    Circle()
      .width(10)
      .height(10)
      .fill(active ? $r('app.color.app_primary') : $r('app.color.step_inactive'))
  }

  @Builder
  stepLine(active: boolean) {
    Line()
      .width(40)
      .height(2)
      .stroke(active ? $r('app.color.app_primary') : $r('app.color.step_inactive'))
      .strokeWidth(2)
      .margin({ left: 6, right: 6 })
  }

  @Builder
  tagButton(label: string, index: number, type: string) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor(this.isSelected(type, index) ? Color.White : $r('app.color.text_secondary'))
        .fontWeight(this.isSelected(type, index) ? FontWeight.Medium : FontWeight.Regular)
    }
    .padding({ top: 8, bottom: 8, left: 16, right: 16 })
    .backgroundColor(this.isSelected(type, index) ? $r('app.color.app_primary') : $r('app.color.card_bg'))
    .borderRadius(20)
    .border({
      width: 1,
      color: this.isSelected(type, index) ? $r('app.color.app_primary') : $r('app.color.border_default')
    })
    .margin({ right: 8 })
    .onClick(() => {
      this.toggleSelect(type, index);
    })
  }

  /** F-A：统一跳转入口。time/budget 传 -1 表示"不限"，服务层按无限制处理。 */
  goNext(time: number, budget: number): void {
    // E8：pushUrl 会抛异常（路由不存在 / 栈满），必须收口；
    // 跳转失败时给用户可读反馈，而不是静默停在原地。
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/StepThree',
        params: {
          category: this.category,
          time: time,
          budget: budget,
          diet: this.dietSelect
        }
      });
    } catch (e) {
      Logger.error('StepTwo: 跳转第三问失败 ' +
        (e instanceof Error ? e.message : JSON.stringify(e)));
      // E8：showToast 自身也可能抛（无 UI 上下文），再包一层避免二次异常
      try {
        this.getUIContext().getPromptAction().showToast({ message: '页面跳转失败，请返回重试' });
      } catch (_) {
        Logger.warn('StepTwo: 跳转失败提示也无法显示');
      }
    }
  }

  isSelected(type: string, index: number): boolean {
    if (type === 'time') {
      return this.timeSelect === index;
    } else if (type === 'budget') {
      return this.budgetSelect === index;
    } else if (type === 'diet') {
      return this.dietSelect.indexOf(index) >= 0;
    }
    return false;
  }

  toggleSelect(type: string, index: number): void {
    if (type === 'time') {
      if (this.timeSelect === index) {
        this.timeSelect = -1;
      } else {
        this.timeSelect = index;
      }
    } else if (type === 'budget') {
      if (this.budgetSelect === index) {
        this.budgetSelect = -1;
      } else {
        this.budgetSelect = index;
      }
    } else if (type === 'diet') {
      const idx = this.dietSelect.indexOf(index);
      if (idx >= 0) {
        const newArr = this.dietSelect.slice();
        newArr.splice(idx, 1);
        this.dietSelect = newArr;
      } else {
        this.dietSelect = [...this.dietSelect, index];
      }
    }
    // 更新下一步按钮状态：时间+预算都选了才能点
    this.canProceed = this.timeSelect >= 0 && this.budgetSelect >= 0;
  }
}

