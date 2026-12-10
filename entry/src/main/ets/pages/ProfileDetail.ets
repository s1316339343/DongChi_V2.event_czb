
@Entry
@Component
struct ProfileDetail {
  @State showContent: boolean = false;
  @State userName: string = '';
  @State userAccount: string = '';

  aboutToAppear(): void {
    // 获取路由传入的参数
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params) {
      this.userName = (params['userName'] as string) || '';
      this.userAccount = (params['userAccount'] as string) || '';
    }

    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  build() {
    Column() {
      // 顶部导航栏
      Row() {
        Text('‹ 返回')
          .fontSize(16)
          .fontColor('#1A1A1A')
          .padding({ left: 4, right: 12, top: 8, bottom: 8 })
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })
        Blank()
        Text('个人资料')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor('#1A1A1A')
        Blank()
        // 右侧等宽占位，保证标题真正居中
        Row().width(56).height(40)
      }
      .width('100%')
      .height(48)
      .padding({ left: 12, right: 12 })

      // 头像
      Column() {
        Text('😊')
          .fontSize(72)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .margin({ top: 32, bottom: 12 })
      .opacity(this.showContent ? 1 : 0)

      // ===== 基本信息卡片 =====
      Column() {
        Row() {
          Text('姓名')
            .fontSize(15)
            .fontColor($r('app.color.text_light'))

          Blank()

          Text(this.userName)
            .fontSize(15)
            .fontColor($r('app.color.text_primary'))
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')
        .padding({ top: 16, bottom: 16 })
        .alignItems(VerticalAlign.Center)

        // 分割线
        Divider()
          .width('100%')
          .color($r('app.color.divider'))
          .height(1)

        Row() {
          Text('账号')
            .fontSize(15)
            .fontColor($r('app.color.text_light'))

          Blank()

          Text(this.userAccount)
            .fontSize(15)
            .fontColor($r('app.color.text_primary'))
            .fontWeight(FontWeight.Medium)
        }
        .width('100%')
        .padding({ top: 16, bottom: 16 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
      .backgroundColor($r('app.color.card_bg'))
      .borderRadius(14)
      .margin({ left: 20, right: 20, top: 24 })
      .opacity(this.showContent ? 1 : 0)
      .translate({ y: this.showContent ? 0 : 20 })

      Blank()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
