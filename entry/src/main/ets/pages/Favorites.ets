/**
 * Favorites - 我的收藏页面
 *
 * 使用 relationalStore 本地数据库查询收藏的菜品。
 * 数据全部来自本地；唯一的对外动作是"点外卖"——它只把关键词交给外部浏览器，
 * 不请求、不上传任何数据（见 ExternalLinkService 的取舍说明）。
 */
import { Logger } from '../service/Logger';
import { common } from '@kit.AbilityKit';
import { DbService, FavoriteDish } from '../service/DbService';
import { RecommendService } from '../service/RecommendService';
import { ExternalLinkService } from '../service/ExternalLinkService';
import { BasicDataSource } from '../model/BasicDataSource';

@Entry
@Component
struct Favorites {
  @State showContent: boolean = false;
  @State favorites: FavoriteDish[] = [];
  /**
   * E5：LazyForEach 的数据源。
   * 为什么同时保留 @State favorites：页面里还有"是否为空""共 N 条"等判断，
   * 它们读数组更直接；数据源只负责让 List 逐项构建。
   */
  private favSource: BasicDataSource<FavoriteDish> = new BasicDataSource<FavoriteDish>();
  @State isLoading: boolean = true;

  aboutToAppear(): void {
    // 仅做进入动画，数据加载延迟到 onPageShow 统一处理
    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  /**
   * 每次页面显示时刷新数据（包括首次打开和从其他页面返回时）
   */
  onPageShow(): void {
    const context = this.getUIContext().getHostContext() as common.Context;
    this.loadFavorites(context);
  }

  /**
   * 从本地数据库加载收藏列表
   */
  async loadFavorites(context: common.Context): Promise<void> {
    this.isLoading = true;
    try {
      this.favorites = await DbService.getAllFavorites(context);
      this.favSource.reload(this.favorites);
    } catch (error) {
      Logger.error('加载收藏列表失败：' + JSON.stringify(error));
      this.favorites = [];
      this.favSource.reload([]);
    } finally {
      this.isLoading = false;
    }
  }

  /**
   * 取消收藏
   */
  async removeFavorite(dish: FavoriteDish): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.Context;
    try {
      await DbService.removeFavorite(context, dish.dishName);
      // 刷新列表
      await this.loadFavorites(context);
      // 标记偏好缓存失效
      RecommendService.markProfileDirty();
    } catch (error) {
      Logger.error('取消收藏失败：' + JSON.stringify(error));
    }
  }

  /**
   * 确认全部删除
   */
  async confirmRemoveAll(): Promise<void> {
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: '确认删除',
        message: '确定要删除全部收藏吗？此操作不可恢复。',
        buttons: [
          {
            text: '取消',
            color: $r('app.color.text_light')
          },
          {
            text: '删除',
            color: $r('app.color.state_danger')
          }
        ]
      });
      if (result.index === 1) {
        const context = this.getUIContext().getHostContext() as common.Context;
        await this.removeAllFavorites(context);
      }
    } catch (error) {
      Logger.error('确认删除对话框出错：' + JSON.stringify(error));
    }
  }

  /**
   * 删除全部收藏
   */
  async removeAllFavorites(context: common.Context): Promise<void> {
    try {
      await DbService.deleteAllFavorites(context);
      await this.loadFavorites(context);
      // 收藏已全部清空，标记偏好缓存失效
      RecommendService.markProfileDirty();
    } catch (error) {
      Logger.error('删除全部收藏失败：' + JSON.stringify(error));
    }
  }

  /**
   * 格式化时间
   */
  formatDate(isoStr: string): string {
    try {
      const date = new Date(isoStr);
      const m = String(date.getMonth() + 1).padStart(2, '0');
      const d = String(date.getDate()).padStart(2, '0');
      return `${m}月${d}日`;
    } catch (_) {
      return isoStr;
    }
  }

  /**
   * 价格显示（无有效价格时显示 -）
   */
  formatCost(cost: number): string {
    return cost > 0 ? '¥' + cost : '-';
  }

  /**
   * 外卖价格显示（无有效价格时显示 -）
   */
  formatDeliveryCost(cost: number): string {
    return cost > 0 ? '约 ¥' + cost : '-';
  }

  /**
   * "看教程" — 本地闭环
   *
   * 做法本来就在本地菜品详情页里（步骤 + 营养），旧实现却弹"联网功能暂未开发"，
   * 等于自己把已经具备的能力堵死。现在直接进详情页。
   */
  openTutorial(dish: FavoriteDish): void {
    try {
      this.getUIContext().getRouter().pushUrl({
        url: 'pages/DishDetail',
        params: {
          name: dish.dishName,
          icon: dish.dishIcon,
          reason: dish.reason,
          difficulty: dish.difficulty,
          time: dish.time,
          cost: dish.cost
        }
      });
    } catch (error) {
      Logger.error('Favorites: 打开菜品详情失败 ' + JSON.stringify(error));
    }
  }

  /**
   * "点外卖" — 外部交接：复制"菜名 + 外卖"，并尝试打开该词的搜索结果。
   * 交接不是下单，绝不伪造业务状态。
   */
  async openDelivery(dish: FavoriteDish): Promise<void> {
    const ui = this.getUIContext();
    const result = await ExternalLinkService.handoff(ui, dish.dishName + ' 外卖');
    ExternalLinkService.toastHandoff(ui, result);
  }

  build() {
    Column() {
      // E6：统一顶部栏；「全部删除」作为右侧动作传入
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
          Text('我的收藏')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        if (this.favorites.length > 0) {
          Text('全部删除')
          .fontSize(13)
          .fontColor('#C62828')
          .width(64)
          .textAlign(TextAlign.End)
          .onClick(() => {
            this.confirmRemoveAll();
          })
        } else {
          Text('  ')
            .fontSize(15)
            .width(64)
        }
      }
      .width('100%')
      .margin({ top: 40, bottom: 8 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      // ========== 内容区 ==========
      if (this.isLoading) {
          // F2：骨架屏替代菊花。菊花只说"在转"，骨架屏告诉用户"很快会有几行卡片"，
          // 感知等待更短；也直接回应任务测试里"不知道在等什么"的反馈。
          Column() {
            ForEach([0, 1, 2], (row: number) => {
              Row() {
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .backgroundColor($r('app.color.surface_alt'))
                Column() {
                  Column()
                    .width('70%')
                    .height(12)
                    .borderRadius(6)
                    .backgroundColor($r('app.color.surface_alt'))
                    .margin({ bottom: 8 })
                  Column()
                    .width('45%')
                    .height(10)
                    .borderRadius(5)
                    .backgroundColor($r('app.color.surface_alt'))
                }
                .alignItems(HorizontalAlign.Start)
                .margin({ left: 12 })
                .layoutWeight(1)
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.card_bg'))
              .borderRadius(14)
              .margin({ bottom: 12 })
            }, (row: number) => row.toString())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8 })
          .opacity(0.7)
      } else if (this.favorites.length === 0) {
        // 空状态
        Column() {
          Text('❤️')
            .fontSize(64)
            .margin({ bottom: 16 })

          Text('暂无收藏')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .margin({ bottom: 8 })

          Text('在推荐结果中点击 ♥ 即可收藏菜品')
            .fontSize(14)
            .fontColor($r('app.color.text_light'))

            // F2：空态必须给一个「下一步做什么」，否则这一页就是死路
            Button() {
              Text('去做一次推荐 →')
                .fontSize(15)
                .fontColor(Color.White)
            }
            .height(44)
            .padding({ left: 24, right: 24 })
            .backgroundColor($r('app.color.app_primary'))
            .borderRadius(22)
            .margin({ top: 20 })
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/StepOne' });
            })
        }
        .width('100%')
        .height('70%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        // 收藏列表
        List() {
            LazyForEach(this.favSource, (dish: FavoriteDish, index: number) => {
              ListItem() {
                this.favoriteCard(dish, index)
              }
            }, (dish: FavoriteDish, index: number) => (dish.id ?? index).toString())
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 36 })
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  favoriteCard(dish: FavoriteDish, index: number) {
    Column() {
      Row() {
        // 菜品图标
        Text(dish.dishIcon || '🍽️')
          .fontSize(40)
          .margin({ right: 16 })

        // 菜品信息
        Column() {
          // 菜名 + 难度
          Row() {
            Text(dish.dishName)
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .layoutWeight(1)

            if (dish.difficulty) {
              Text(dish.difficulty)
                .fontSize(13)
                .fontColor('#FFB300')
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 时间 + 价格
          Row() {
            Row() {
              Text('⏱')
                .fontSize(12)
                .margin({ right: 3 })
              Text(dish.time || dish.cookTime || '')
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
            }
            .margin({ right: 16 })

            Row() {
              Text('💰')
                .fontSize(12)
                .margin({ right: 3 })
              Text('自做' + this.formatCost(dish.cookCost) + '/外卖' + this.formatCost(dish.deliveryCost))
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
            }
          }
          .width('100%')
          .margin({ top: 6 })
          .alignItems(VerticalAlign.Center)

          // 推荐理由
          if (dish.reason) {
            Text(dish.reason)
              .fontSize(12)
              .fontColor($r('app.color.text_light'))
              .width('100%')
              .margin({ top: 6 })
              .lineHeight(16)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }

          // 收藏时间
          if (dish.createdAt) {
            Text('收藏于 ' + this.formatDate(dish.createdAt))
              .fontSize(11)
              .fontColor($r('app.color.text_disabled'))
              .width('100%')
              .margin({ top: 6 })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // 取消收藏按钮
        Column() {
          Text('❤️')
            .fontSize(22)
        }
        .width(40)
        .height(40)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .onClick(() => {
          this.removeFavorite(dish);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // 自己做 vs 外卖对比
      Row() {
        // 自己做
        Column() {
          Text('👨‍🍳 自己做')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))

          Text(dish.cookTime)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })

          Text(this.formatCost(dish.cookCost))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.state_success'))
            .margin({ top: 2 })

          Button() {
            Text('看教程')
              .fontSize(12)
              .fontColor(Color.White)
          }
          .width(80)
          .height(28)
          .backgroundColor($r('app.color.state_success'))
          .borderRadius(14)
          .margin({ top: 8 })
          .onClick(() => {
            this.openTutorial(dish);
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .padding(10)

        // VS
        Text('VS')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_light'))

        // 点外卖
        Column() {
          Text('🛵 点外卖')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))

          Text(dish.deliveryTime)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })

          Text(this.formatDeliveryCost(dish.deliveryCost))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.app_primary'))
            .margin({ top: 2 })

          Button() {
            Text('点外卖')
              .fontSize(12)
              .fontColor(Color.White)
          }
          .width(80)
          .height(28)
          .backgroundColor($r('app.color.app_primary'))
          .borderRadius(14)
          .margin({ top: 8 })
          .onClick(async () => {
            await this.openDelivery(dish);
          })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .padding(10)
      }
      .width('100%')
      .padding({ top: 12 })
      .margin({ top: 8 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(14)
    .padding(16)
    .shadow({ radius: 4, color: 'rgba(0,0,0,0.04)', offsetY: 2 })
    .margin({ top: index > 0 ? 12 : 0 })
    .opacity(this.showContent ? 1 : 0)
    .translate({ y: this.showContent ? 0 : 20 + index * 10 })
    .animation({ duration: 400 + index * 80, curve: Curve.Smooth })
  }
}
