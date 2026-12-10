/**
 * PageHeader — 统一的顶部返回栏（E6）
 *
 * 为什么抽出来
 * -----------
 * 原先 13 个页面各写一份"← + Blank + 标题"的 Row，行数 20–30 行不等。
 * 问题不在重复本身，而在**改一处忘一处**：返回箭头的大小、标题字重、
 * 边距只要有一个页面不同，用户就会觉得"这不是同一个 App"。
 *
 * 为什么没有做"所有页面一律换掉"
 * ---------------------------
 * 13 处里有 6 处带页面特有内容：
 *   · 收藏 / 决策记录：右侧有"全部删除"（危险操作，位置和确认流程必须差异对待）
 *   · 第二问 / 第三问：整条是三步进度指示器，不是标题栏
 *   · 推荐页 / 冰箱页：一个是"换一批"操作条，一个是带冰箱切换的复合栏
 * 强行统一会把这些差异抹平，反而降低可用性。所以这里只统一**同构的那一类**，
 * 其余的保留原样，并在清单里写明原因——"抽了组件"不等于"到处都用它"。
 */

@Component
export struct PageHeader {
  /** 标题文案（居中） */
  @Prop title: string = '';
  /** 可选副标题（小字，标题下方） */
  @Prop subtitle: string = '';
  /**
   * 右侧是否有动作（如「全部删除」）。
   * 为什么用布尔开关而不是判断 builder 是否为空：ArkTS 无法在运行时判断 @BuilderParam 是否被传入，
   * 所以显式声明"有没有动作"，再决定右侧放动作还是放等宽占位——标题才能真居中。
   */
  @Prop hasAction: boolean = false;
  /** 右侧动作内容（由调用方以 @Builder 传入） */
  @BuilderParam action: () => void = this.emptyAction;

  @Builder
  emptyAction() {
  }

  build() {
    Row() {
      Text('←')
        .fontSize(22)
        .fontColor($r('app.color.text_primary'))
        .width(44)
        .height(44)
        .textAlign(TextAlign.Start)
        .onClick(() => {
          this.getUIContext().getRouter().back();
        })

      Blank()

      Column() {
        Text(this.title)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(11)
            .fontColor($r('app.color.text_light'))
            .margin({ top: 2 })
        }
      }
      .alignItems(HorizontalAlign.Center)

      Blank()

      // 右侧：有动作就渲染动作，没有就放与左箭头等宽的占位，保证标题真正居中
      if (this.hasAction) {
        this.action()
      } else {
        Row()
          .width(44)
          .height(44)
      }
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }
}
