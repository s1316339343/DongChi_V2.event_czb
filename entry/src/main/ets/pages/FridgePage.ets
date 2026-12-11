import { common } from '@kit.AbilityKit';
import { UiAction } from '../service/UiAction';
import { Logger } from '../service/Logger';
/**
 * FridgePage - 我的冰箱（冰箱列表页）
 *
 * 类似收藏页风格，展示所有已创建的冰箱。
 * 两种模式：
 *   普通模式 - 从"我的"页面进入，可添加/编辑/删除冰箱
 *   选择模式 - 从 StepThree 进入，选中冰箱后返回 StepThree 并加载食材
 */
import { DbService, FridgeInfo } from '../service/DbService';
import { FridgeState } from '../service/FridgeState';
import { BasicDataSource } from '../model/BasicDataSource';

@Entry
@Component
struct FridgePage {
  @State showContent: boolean = false;
  @State fridges: FridgeInfo[] = [];
  /** S8：LazyForEach 数据源（与收藏/记录页同一写法） */
  private fridgeSource: BasicDataSource<FridgeInfo> = new BasicDataSource<FridgeInfo>();
  @State isLoading: boolean = true;
  @State savedName: string = '';
  @State showSavedTip: boolean = false;
  /** 保存提示的自动隐藏定时器，页面销毁时必须清理 */
  private savedTipTimer: number = -1;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params) {
      if (params['mode'] === 'select') {
        FridgeState.triggerMode = true;
      }
      if (params['saved'] === true && params['savedName']) {
        this.savedName = params['savedName'] as string;
        this.showSavedTip = true;
        this.savedTipTimer = setTimeout(() => {
          this.showSavedTip = false;
          this.savedTipTimer = -1;
        }, 2500);
      }
    }

    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  onPageShow(): void {
    this.loadFridges();
  }

  /**
   * 页面销毁时清理未触发的定时器，避免回调打到已销毁的组件上
   */
  aboutToDisappear(): void {
    if (this.savedTipTimer !== -1) {
      clearTimeout(this.savedTipTimer);
      this.savedTipTimer = -1;
    }
    // 选择模式标志是一次性状态，离开页面必须复位，
    // 否则下次正常进入时标题与点击行为都会残留为"选择冰箱"
    FridgeState.triggerMode = false;
  }

  async loadFridges(): Promise<void> {
    this.isLoading = true;
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      this.fridges = await DbService.getAllFridges(context);
      this.fridgeSource.reload(this.fridges);
    } catch (e) {
      Logger.error('FridgePage: 加载冰箱列表失败' + JSON.stringify(e));
      this.fridges = [];
      this.fridgeSource.reload(this.fridges);
    } finally {
      this.isLoading = false;
    }
  }

  /** 新建冰箱 */
  goToAddFridge(): void {
    try {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/FridgeEditPage', params: {} });
    } catch (error) {
      Logger.error('FridgePage: 打开新建冰箱页失败 ' + JSON.stringify(error));
    }
  }

  /** 编辑已有冰箱 */
  goToEditFridge(fridge: FridgeInfo): void {
    if (FridgeState.triggerMode) {
      // 选择模式：直接选中后返回 StepThree
      this.selectFridge(fridge);
    } else {
      // 普通模式：跳转编辑
      FridgeState.triggerMode = false;
      try {
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/FridgeEditPage',
          params: { fridgeId: fridge.id, fridgeName: fridge.name }
        });
      } catch (error) {
        Logger.error('FridgePage: 打开冰箱编辑页失败 ' + JSON.stringify(error));
      }
    }
  }

  /** 选择模式 — 选中冰箱，返回 StepThree */
  selectFridge(fridge: FridgeInfo): void {
    FridgeState.selectedFridgeId = fridge.id;
    FridgeState.triggerMode = false;
    this.getUIContext().getRouter().back();
  }

  /** 删除冰箱 */
  async deleteFridge(fridge: FridgeInfo): Promise<void> {
    try {
      const data = await this.getUIContext().getPromptAction().showDialog({
        title: '删除冰箱',
        message: '确定要删除"' + fridge.name + '"吗？已选食材将丢失。',
        buttons: [
          { text: '取消', color: $r('app.color.text_light') },
          { text: '删除', color: $r('app.color.state_danger') }
        ]
      });
      if (data.index === 1) {
        const context = this.getUIContext().getHostContext() as common.Context;
        await DbService.deleteFridge(context, fridge.id);
        await this.loadFridges();
      }
    } catch (e) {
      // 区分"用户取消"与"DB 删除失败"，避免把真实故障记为取消而掩盖问题
      Logger.error('FridgePage: 删除冰箱失败' + JSON.stringify(e));
      UiAction.toast(this.getUIContext(), { message: '删除失败，请重试', duration: 2000 });
    }
  }

  /** 确认全部删除 */
  confirmDeleteAll(): void {
    this.getUIContext().getPromptAction().showDialog({
      title: '全部删除',
      message: '确定要删除所有冰箱吗？此操作不可恢复。',
      buttons: [
        { text: '取消', color: $r('app.color.text_light') },
        { text: '全部删除', color: $r('app.color.state_danger') }
      ]
    }).then((data) => {
      if (data.index === 1) {
        this.deleteAllFridges();
      }
    }).catch(() => {
      Logger.error('FridgePage: 全部删除对话框取消');
    });
  }

  /** 执行全部删除 */
  async deleteAllFridges(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      await DbService.deleteAllFridges(context);
      await this.loadFridges();
    } catch (e) {
      Logger.error('FridgePage: 全部删除失败' + JSON.stringify(e));
    }
  }

  /** 格式化时间 */
  formatDate(isoStr: string): string {
    try {
      const date = new Date(isoStr);
      const m = String(date.getMonth() + 1).padStart(2, '0');
      const d = String(date.getDate()).padStart(2, '0');
      return m + '月' + d + '日';
    } catch (_) {
      return isoStr;
    }
  }

  build() {
    Column() {
      // ===== 顶部导航栏 =====
      Row() {
        Text('←')
          .fontSize(22)
          .fontColor($r('app.color.text_primary'))
          .onClick(() => {
            if (FridgeState.triggerMode) {
              FridgeState.triggerMode = false;
            }
            this.getUIContext().getRouter().back();
          })

        Blank()

        Column() {
          Text(FridgeState.triggerMode ? '选择冰箱' : '我的冰箱')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          if (FridgeState.triggerMode) {
            Text('选择冰箱自动加载食材到 StepThree')
              .fontSize(11)
              .fontColor($r('app.color.text_light'))
          } else {
            Text('管理家里的冰箱')
              .fontSize(11)
              .fontColor($r('app.color.text_light'))
          }
        }
        .alignItems(HorizontalAlign.Center)

        Blank()

        if (this.savedName && this.showSavedTip) {
          Text('✓ 已保存至' + this.savedName)
            .fontSize(12)
            .fontColor($r('app.color.app_primary'))
            .fontWeight(FontWeight.Medium)
        } else if (this.fridges.length > 0) {
          Text('全部删除')
            .fontSize(13)
            .fontColor($r('app.color.state_danger'))
            .onClick(() => {
              this.confirmDeleteAll();
            })
        } else {
          Text('  ')
            .fontSize(13)
            .fontColor($r('app.color.text_light'))
        }
      }
      .width('100%')
      // U4：与其它页一致 —— 顶部留 40vp 避开状态栏（此前没有，返回箭头与标题被状态栏压住）
      .margin({ top: 40 })
      .padding({ left: 20, right: 20, top: 16, bottom: 16 })
      .alignItems(VerticalAlign.Center)

      // ===== 保存提示横幅 =====
      if (this.savedName && this.showSavedTip) {
        Row() {
          Text('✓ 已保存至' + this.savedName)
            .fontSize(13)
            .fontColor(Color.White)
        }
        .width('90%')
        .padding({ top: 10, bottom: 10 })
        .backgroundColor($r('app.color.app_primary'))
        .borderRadius(12)
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 8 })
      }

      // ===== 内容区 =====
      if (this.isLoading) {
          // F2：骨架屏（与收藏页同口径）。本页空态已有「添加冰箱」按钮，引导动作不缺，只换加载态。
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
                  Column().width(72).height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt'))
                  Column().width(56).height(9).borderRadius(5).backgroundColor($r('app.color.surface_alt')).margin({ left: 8 })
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
      } else if (this.fridges.length === 0 && !FridgeState.triggerMode) {
        // 空状态
        Column() {
          Text('🧊')
            .fontSize(64)
            .margin({ bottom: 16 })
          Text('暂无冰箱数据')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .margin({ bottom: 8 })
          Text('点击下方添加冰箱，维护常备食材')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
        }
        .width('100%')
        .height('70%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .opacity(this.showContent ? 1 : 0)
      } else if (this.fridges.length === 0 && FridgeState.triggerMode) {
        // 选择模式无冰箱
        Column() {
          Text('🧊')
            .fontSize(64)
            .margin({ bottom: 16 })
          Text('暂无可选的冰箱')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('请先在"我的→我的冰箱"中添加冰箱')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))
            .margin({ top: 8 })
        }
        .width('100%')
        .height('70%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .opacity(this.showContent ? 1 : 0)
      } else {
        // 冰箱列表（S8：Scroll+ForEach → List+LazyForEach，与收藏/记录页同口径）
        List() {
          LazyForEach(this.fridgeSource, (fridge: FridgeInfo, index: number) => {
            ListItem() {
              this.fridgeCard(fridge, index)
            }
          }, (fridge: FridgeInfo) => String(fridge.id))
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 100 })
        .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
      }

      // ===== 底部按钮（仅非选择模式显示"添加冰箱"）=====
      if (!FridgeState.triggerMode) {
        Button() {
          Row() {
            Text('＋')
              .fontSize(20)
              .fontColor(Color.White)
              .margin({ right: 6 })
            Text('添加冰箱')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
          }
        }
        .width('90%')
        .height(50)
        .backgroundColor($r('app.color.app_primary'))
        .borderRadius(25)
        .margin({ bottom: 36 })
        .onClick(() => {
          this.goToAddFridge();
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  fridgeCard(fridge: FridgeInfo, index: number) {
    Column() {
      Row() {
        // 冰箱信息
        Column() {
          // 第一行：名称 + 食材数
          Row() {
            Text('🧊')
              .fontSize(24)
              .margin({ right: 10 })
            Text(fridge.name)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
          }
          .alignItems(VerticalAlign.Center)

          // 食材预览
          Text(fridge.ingredients.length > 0 ?
            fridge.ingredients.slice(0, 6).join('、') + (fridge.ingredients.length > 6 ? '...' : '') :
            '暂无食材')
            .fontSize(13)
            .fontColor($r('app.color.text_light'))
            .margin({ top: 6 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Row() {
            Text(fridge.ingredients.length + ' 种食材')
              .fontSize(12)
              .fontColor($r('app.color.app_primary'))
            Text(' · ' + this.formatDate(fridge.updatedAt))
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
              .margin({ left: 6 })
          }
          .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (FridgeState.triggerMode) {
          // 选择模式：显示"使用"按钮
          Button('使用此冰箱')
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(16)
            .height(32)
            .padding({ left: 14, right: 14 })
            .onClick(() => {
              this.selectFridge(fridge);
            })
        } else {
          // 普通模式：右侧箭头 + 长按删除提示
          Column() {
            Text('›')
              .fontSize(22)
              .fontColor($r('app.color.text_disabled'))
            Text('长按删除')
              .fontSize(10)
              .fontColor($r('app.color.text_disabled'))
              .margin({ top: 2 })
          }
        }
      }
      .width('100%')
      .padding(16)

      // 食材标签快速预览
      if (fridge.ingredients.length > 0) {
        Flex({
          direction: FlexDirection.Row,
          wrap: FlexWrap.Wrap,
          justifyContent: FlexAlign.Start,
          alignItems: ItemAlign.Center
        }) {
          ForEach(fridge.ingredients.slice(0, 12), (item: string) => {
            Text(item)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .padding({ top: 3, bottom: 3, left: 8, right: 8 })
              .backgroundColor($r('app.color.surface_muted'))
              .borderRadius(10)
              .margin({ right: 6, bottom: 6 })
          }, (item: string) => item)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 12 })
      }
    }
    .width('100%')
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(14)
    .shadow({ radius: 4, color: 'rgba(0,0,0,0.04)', offsetY: 2 })
    .margin({ top: index > 0 ? 12 : 0 })
    .opacity(this.showContent ? 1 : 0)
    .translate({ y: this.showContent ? 0 : 20 + index * 10 })
    .animation({ duration: 400 + index * 80, curve: Curve.Smooth })
    .onClick(() => {
      this.goToEditFridge(fridge);
    })
    .gesture(
      LongPressGesture({ repeat: false })
        .onAction(() => {
          if (!FridgeState.triggerMode) {
            this.deleteFridge(fridge);
          }
        })
    )
  }
}
