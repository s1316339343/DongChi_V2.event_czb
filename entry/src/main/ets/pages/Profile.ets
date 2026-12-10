
// 默认账号（自动登录用）
const DEFAULT_ACCOUNT: string = 'admin';
const DEFAULT_USERNAME: string = '本地测试';

@Entry
@Component
struct Profile {
  @State showContent: boolean = false;

  @State userName: string = DEFAULT_USERNAME;
  @State userAccount: string = DEFAULT_ACCOUNT;

  aboutToAppear(): void {
    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  build() {
    Stack() {
      // ========== 主页面内容 ==========
      Column() {
        // 顶部导航栏
        // U1e 诊断：先放一条不含文字的纯色条（若它也看不见 => 是位置/裁剪问题；
        // 若色条可见但没有文字 => 是文字渲染问题）
        Column() {
          Row()
            .width('100%')
            .height(12)
            .backgroundColor('#FF6B35')
          Row() {
            Text('‹ 返回')
              .fontSize(15)
              .fontColor('#1A1A1A')
              .width(64)
              .textAlign(TextAlign.Start)
              .padding({ top: 10, bottom: 10 })
              .onClick(() => {
                this.getUIContext().getRouter().back();
              })
            Column() {
              Text('我的')
                .fontSize(17)
                .fontWeight(FontWeight.Medium)
                .fontColor('#1A1A1A')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
            Text('  ')
              .fontSize(15)
              .width(64)
          }
          .width('100%')
          .height(52)
          .padding({ left: 12, right: 12 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')

        // 头像/用户区域 - 点击查看个人资料
        Column() {
          Text('😊')
            .fontSize(64)

          Text(this.userName)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .margin({ top: 12 })

          Text('点击查看个人资料')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
            .margin({ top: 6 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .margin({ top: 40, bottom: 40 })
        .opacity(this.showContent ? 1 : 0)
        .onClick(() => {
          this.getUIContext().getRouter().pushUrl({
            url: 'pages/ProfileDetail',
            params: {
              userName: this.userName,
              userAccount: this.userAccount
            }
          });
        })

        // 功能列表
        Column() {
          this.menuItem('📋', '我的决策记录', '查看历史决策', () => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/DecisionRecords',
              params: {}
            });
          })
          this.menuItem('❤️', '我的收藏', '收藏的菜品和推荐', () => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/Favorites',
              params: {}
            });
          })
          this.menuItem('🧊', '我的冰箱', '维护常备食材，推荐自动匹配', () => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/FridgePage',
              params: {}
            });
          })
          this.menuItem('📊', '我的饮食统计仪表盘', '决策数据可视化分析', () => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/DietDashboard',
              params: {}
            });
          })
          this.menuItem('🤖', 'AI 能力设置', '配置云端大模型（阿里云百炼），可随时关闭', () => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/AiSettings',
              params: {}
            });
          })
          this.menuItem('💬', '意见反馈', '告诉我们你的想法', () => {
            this.getUIContext().getPromptAction().showDialog({
              message: '目前处于开发阶段，仅为本地使用，意见反馈渠道，WX：Song1316339343；邮箱：1316339343@qq.com',
              buttons: [{ text: '确定', color: $r('app.color.app_primary') }]
            });
          })
          this.menuItem('📖', '关于懂吃', 'v2.0.1 · 构建 U1d', () => {
            this.getUIContext().getPromptAction().showDialog({
              message: '懂吃 v2.0.0\n检索增强的饮食决策系统：本地确定性检索负责硬约束，云端大模型只做候选内排序与理由生成；' +
                '未配置 Key 或断网时自动降级本地引擎，功能不中断。',
              buttons: [{ text: '确定', color: $r('app.color.app_primary') }]
            });
          })
        }
        .width('100%')
        .padding({ left: 24, right: 24 })
        .opacity(this.showContent ? 1 : 0)
        .translate({ y: this.showContent ? 0 : 20 })

        Blank()
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.app_bg'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  menuItem(icon: string, title: string, desc: string, onClick?: () => void) {
    Row() {
      Text(icon)
        .fontSize(24)
        .margin({ right: 16 })

      Column() {
        Text(title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))

        Text(desc)
          .fontSize(13)
          .fontColor($r('app.color.text_light'))
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)

      Blank()

      Text('›')
        .fontSize(22)
        .fontColor($r('app.color.text_disabled'))
    }
    .width('100%')
    .padding({ top: 16, bottom: 16 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(12)
    .onClick(() => {
      if (onClick) {
        onClick();
      }
    })
  }
}
