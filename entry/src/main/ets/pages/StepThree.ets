import { common } from '@kit.AbilityKit';
import { UiAction } from '../service/UiAction';
import { Logger } from '../service/Logger';
import { DbService } from '../service/DbService';
import { FridgeState } from '../service/FridgeState';
import { IngredientCategory, INGREDIENT_CATEGORIES } from '../service/IngredientCategories';
import { CATEGORY_NAMES, DIET_LABELS } from '../service/DishTypes';


@Entry
@Component
struct StepThree {
  // 接收前两问参数
  @State category: number = 0;
  @State time: number = -1;
  @State budget: number = -1;
  @State diet: number[] = [];

  // 食材相关
  @State selectedIngredients: string[] = [];
  @State customIngredient: string = '';
  /** F4：录入反馈 —— 刚添加的食材做一次缩放脉冲，让"加进去了"有可见反馈 */
  @State lastAdded: string = '';
  @State addedPulse: number = 1;
  @State showContent: boolean = false;
  @State hasNoIngredients: boolean = false;

  categories: string[] = CATEGORY_NAMES;
  dietLabels: string[] = DIET_LABELS;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    if (params) {
      if (params['category'] !== undefined) this.category = params['category'] as number;
      if (params['time'] !== undefined) this.time = params['time'] as number;
      if (params['budget'] !== undefined) this.budget = params['budget'] as number;
      if (params['diet'] !== undefined) this.diet = params['diet'] as number[];
    }

    this.getUIContext().animateTo({ duration: 500, curve: Curve.Smooth }, () => {
      this.showContent = true;
    });
  }

  /**
   * 每次页面显示时检测是否有从冰箱选中的食材
   */
  onPageShow(): void {
    if (FridgeState.selectedFridgeId > 0) {
      this.loadSelectedFridgeIngredients(FridgeState.selectedFridgeId);
      FridgeState.selectedFridgeId = 0;
      FridgeState.triggerMode = false;
    }
  }

  /**
   * 加载指定冰箱的食材
   */
  async loadSelectedFridgeIngredients(fridgeId: number): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const fridge = await DbService.getFridgeById(context, fridgeId);
      if (fridge && fridge.ingredients.length > 0) {
        this.selectedIngredients = fridge.ingredients;
        this.hasNoIngredients = false;
        UiAction.toast(this.getUIContext(), { message: '已加载「' + fridge.name + '」的食材', duration: 1500 });
      }
    } catch (e) {
      Logger.error('StepThree: 加载冰箱食材失败' + JSON.stringify(e));
    }
  }

  /** 跳转到冰箱选择页 */
  goToSelectFridge(): void {
    FridgeState.triggerMode = true;
    try {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/FridgePage', params: { mode: 'select' } });
    } catch (error) {
      // 跳转失败时必须把 triggerMode 复原，否则下次回到本页会误判为"已被选中"
      FridgeState.triggerMode = false;
      Logger.error('StepThree: 打开冰箱选择页失败 ' + JSON.stringify(error));
    }
  }

  build() {
    Column() {
      // 顶部进度条（三问全亮）+ 返回按钮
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
            this.stepLine(true)
            this.stepDot(2, true)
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
      .margin({ top: 40, bottom: 12 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)

      // 标题区域
      Text('第三问')
        .fontSize(14)
        .fontColor($r('app.color.app_primary'))
        .fontWeight(FontWeight.Medium)
        .letterSpacing(4)
        .margin({ bottom: 4 })

      Text('现在家里有什么食材？')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .margin({ bottom: 4 })

      Text('只选食材（原料）—— 吃哪道菜由系统来挑')
        .fontSize(13)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 6 })
      Text('葱姜蒜、油盐酱醋也算食材，在「调味佐料」里：有就选，没有就空着')
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 4 })
      Text('不选调料不会少推荐菜，只会让"家里全都有"的判断少一层依据')
        .fontSize(12)
        .fontColor($r('app.color.text_light'))
        .margin({ top: 2 })
        .fontSize(13)
        .fontColor($r('app.color.text_light'))
        .margin({ bottom: 8 })
        .textAlign(TextAlign.Center)
        .padding({ left: 16, right: 16 })

      // 已选食材概览 + 清空
      if (this.hasNoIngredients) {
        Row() {
          Text('🈚 你选择了家里没有任何食材')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.app_primary'))
          Blank()
          Text('取消')
            .fontSize(12)
            .fontColor($r('app.color.text_light'))
            .onClick(() => {
              this.hasNoIngredients = false;
            })
        }
        .width('100%')
        .padding({ left: 4, right: 4, bottom: 6 })
      } else if (this.selectedIngredients.length > 0) {
        Row() {
          Text('已选 ' + this.selectedIngredients.length + ' 种食材')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.app_primary'))
          // U2：那一排是可横向滑动的，右端被裁属于正常截断；超过 6 个时给出提示，
          // 避免用户以为界面坏了。
          if (this.selectedIngredients.length > 6) {
            Text('· 左右滑动查看全部')
              .fontSize(11)
              .fontColor($r('app.color.text_light'))
              .margin({ left: 6 })
          }
          Blank()
          Text('清空')
            .fontSize(12)
            .fontColor($r('app.color.text_light'))
            .onClick(() => {
              this.selectedIngredients = [];
              this.hasNoIngredients = false;
            })
        }
        .width('100%')
        .padding({ left: 4, right: 4, bottom: 6 })

        // ===== 已选食材标签展示（横向滑动，单行高度）=====
        Scroll() {
          Row() {
            ForEach(this.selectedIngredients, (item: string) => {
              Row() {
                Text(item)
                  .fontSize(12)
                  .fontColor(Color.White)
                  .margin({ right: 4 })
                Text('✕')
                  .fontSize(10)
                  .fontColor('rgba(255,255,255,0.7)')
              }
              .padding({ top: 4, bottom: 4, left: 10, right: 10 })
              .backgroundColor($r('app.color.app_primary'))
              .borderRadius(14)
              .margin({ right: 6 })
              .onClick(() => {
                this.removeIngredient(item);
              })
            }, (item: string) => item)
          }
          .width('auto')
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .height(36)
        .margin({ bottom: 8 })
      }
      // F4：录入反馈条 —— 只在刚添加后出现，2 秒后自然消失（由下一次输入覆盖）
      if (this.lastAdded.length > 0) {
        Row() {
          Text('✓ 已加入：' + this.lastAdded)
            .fontSize(12)
            .fontColor('#2E7D32')
        }
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor('rgba(76,175,80,0.12)')
        .borderRadius(12)
        .scale({ x: this.addedPulse, y: this.addedPulse })
        .margin({ bottom: 8 })
      }


      // 自定义食材输入
      Row() {
        TextInput({ placeholder: '输入不在列表中的食材，如瑶柱、松茸...', text: this.customIngredient })
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .placeholderColor($r('app.color.text_light'))
          .backgroundColor($r('app.color.card_bg'))
          .borderRadius(20)
          .padding({ left: 16, right: 8 })
          .onChange((value: string) => {
            this.customIngredient = value;
          })
          .onSubmit(() => {
            this.addCustomIngredient();
          })

        Button() {
          Text('添加')
            .fontSize(14)
            .fontColor(Color.White)
        }
        .width(60)
        .height(36)
        .backgroundColor($r('app.color.app_primary'))
        .borderRadius(18)
        .margin({ left: 8 })
        .onClick(() => {
          this.addCustomIngredient();
        })
      }
      .width('100%')
      .margin({ bottom: 8 })

      // ===== "使用预定的冰箱"按钮 =====
      Row() {
        Text('🧊 使用预定的冰箱')
          .fontSize(13)
          .fontColor($r('app.color.app_primary'))
          .fontWeight(FontWeight.Medium)

        Blank()

        Text('›')
          .fontSize(18)
          .fontColor($r('app.color.app_primary'))
      }
      .width('100%')
      .padding({ top: 8, bottom: 8, left: 12, right: 12 })
      .backgroundColor('rgba(255,107,53,0.06)')
      .borderRadius(10)
      .margin({ bottom: 8 })
      .onClick(() => {
        this.goToSelectFridge();
      })

      // 滚动内容区 - 食材分类标签
      Scroll() {
        Column() {
          ForEach(INGREDIENT_CATEGORIES, (category: IngredientCategory, catIndex: number) => {
            this.ingredientCategory(category, catIndex)
          }, (item: IngredientCategory) => item.name)
        }
        .width('100%')
        // U6：底部留白，避免最后一行食材贴住（或被下方按钮压住）看起来被遮
        .padding({ bottom: 20 })
      }
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)

      // ===== "什么都没有" 按钮 =====
      Button() {
        Row() {
          Text('🈚')
            .fontSize(18)
            .margin({ right: 6 })
          Text('我家里什么食材都没有')
            .fontSize(15)
            .fontColor(this.hasNoIngredients ? Color.White : $r('app.color.app_primary'))
            .fontWeight(FontWeight.Medium)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .width('80%')
      .height(44)
      .backgroundColor(this.hasNoIngredients ? $r('app.color.app_primary') : 'rgba(255,107,53,0.10)')
      .borderRadius(22)
      .border({
        width: this.hasNoIngredients ? 0 : 1.5,
        color: $r('app.color.app_primary')
      })
.margin({ bottom: 12 })
      .onClick(() => {
        this.selectedIngredients = [];
        this.hasNoIngredients = !this.hasNoIngredients;
      })

      // 底部 AI推荐按钮
      Button() {
        Row() {
          Text(this.hasNoIngredients ? 'AI 推荐（无食材）→' : 'AI 根据食材推荐 →')
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isButtonEnabled() ? Color.White : $r('app.color.text_light'))

          if (!this.hasNoIngredients && this.selectedIngredients.length > 0) {
            Text('(' + this.selectedIngredients.length + ')')
              .fontSize(12)
              .fontColor(Color.White)
              .margin({ left: 4 })
          }
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }
      .width('80%')
      .height(52)
      .backgroundColor(this.isButtonEnabled() ? $r('app.color.app_primary') : $r('app.color.surface_muted'))
      .borderRadius(26)
.margin({ bottom: 56 })
      .enabled(this.isButtonEnabled())
      .opacity(this.showContent ? 1 : 0)
      .onClick(() => {
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/Recommend',
          params: {
            category: this.category,
            time: this.time,
            budget: this.budget,
            diet: this.diet,
            ingredients: this.selectedIngredients,
            hasNoIngredients: this.hasNoIngredients
          }
        });
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .padding({ left: 20, right: 20 })
.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  /**
   * 判断底部按钮是否可用
   */
  isButtonEnabled(): boolean {
    return this.hasNoIngredients || this.selectedIngredients.length > 0;
  }

  /**
   * 添加自定义食材
   */
  /**
   * F4：录入反馈动效 —— 添加成功后做一次 1 → 1.15 → 1 的缩放脉冲。
   * 为什么值得做：任务测试里 3 人卡在第三问，其中一人说"没有我需要的菜品啊"，
   * 说明他们不确定"我输入的东西到底有没有被收进去"。一次可见的脉冲比一句 toast 更直接。
   */
  private pulseAdded(name: string): void {
    this.lastAdded = name;
    this.getUIContext().animateTo({ duration: 140, curve: Curve.EaseOut }, () => {
      this.addedPulse = 1.15;
    });
    this.getUIContext().animateTo({ duration: 220, delay: 150, curve: Curve.EaseIn }, () => {
      this.addedPulse = 1;
    });
  }

  addCustomIngredient(): void {
    const trimmed = this.customIngredient.trim();
    if (trimmed.length > 0 && this.selectedIngredients.indexOf(trimmed) < 0) {
      this.selectedIngredients = [...this.selectedIngredients, trimmed];
      // F4：添加成功 → 触发一次可见脉冲
      this.pulseAdded(trimmed);
      // 用户手动添加食材时，自动取消"无食材"状态
      if (this.hasNoIngredients) {
        this.hasNoIngredients = false;
      }
    }
    this.customIngredient = '';
  }

  /**
   * 切换食材选择
   */

  toggleIngredient(item: string): void {
    const idx = this.selectedIngredients.indexOf(item);
    if (idx >= 0) {
      const newArr = this.selectedIngredients.slice();
      newArr.splice(idx, 1);
      this.selectedIngredients = newArr;
    } else {
      this.selectedIngredients = [...this.selectedIngredients, item];
      // 用户选择食材时，自动取消"无食材"状态
      if (this.hasNoIngredients) {
        this.hasNoIngredients = false;
      }
    }
  }

  /**
   * 移除单个已选食材
   */
  removeIngredient(item: string): void {
    const idx = this.selectedIngredients.indexOf(item);
    if (idx >= 0) {
      const newArr = this.selectedIngredients.slice();
      newArr.splice(idx, 1);
      this.selectedIngredients = newArr;
    }
  }

  /**
   * 判断分类中是否所有食材都已选中
   */
  isCategoryAllSelected(items: string[]): boolean {
    for (const item of items) {
      if (this.selectedIngredients.indexOf(item) < 0) {
        return false;
      }
    }
    return true;
  }

  /**
   * 切换分类全选/取消全选
   */
  toggleCategorySelectAll(items: string[]): void {
    const allSelected = this.isCategoryAllSelected(items);
    if (allSelected) {
      // 取消全选：从 selectedIngredients 中移除该分类的所有食材
      let newArr = this.selectedIngredients.slice();
      for (const item of items) {
        const idx = newArr.indexOf(item);
        if (idx >= 0) {
          newArr.splice(idx, 1);
        }
      }
      this.selectedIngredients = newArr;
    } else {
      // 全选：添加该分类中所有未选中的食材
      let newArr = this.selectedIngredients.slice();
      for (const item of items) {
        if (newArr.indexOf(item) < 0) {
          newArr = [...newArr, item];
        }
      }
      this.selectedIngredients = newArr;
    }
    // 用户操作时取消"无食材"状态
    if (this.hasNoIngredients) {
      this.hasNoIngredients = false;
    }
  }

  @Builder
  ingredientCategory(category: IngredientCategory, catIndex: number) {
    Column() {
      // 分类标题 + 全选/取消全选
      Row() {
        Row() {
          Text(category.icon)
            .fontSize(18)
            .margin({ right: 6 })
          Text(category.name)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }

        Blank()

        // 全选/取消全选按钮
        Text(this.isCategoryAllSelected(category.items) ? '取消全选' : '全选')
          .fontSize(12)
          .fontColor($r('app.color.app_primary'))
          .fontWeight(FontWeight.Medium)
          .padding({ top: 2, bottom: 2, left: 10, right: 10 })
          .backgroundColor('rgba(255,107,53,0.08)')
          .borderRadius(10)
          .onClick(() => {
            this.toggleCategorySelectAll(category.items);
          })
      }
      .width('100%')
      .margin({ top: catIndex > 0 ? 12 : 4, bottom: 8 })

      // 食材标签（流式布局使用Wrap）
      Flex({
        direction: FlexDirection.Row,
        wrap: FlexWrap.Wrap,
        justifyContent: FlexAlign.Start,
        alignItems: ItemAlign.Center
      }) {
        ForEach(category.items, (item: string) => {
          this.ingredientTag(item)
        }, (item: string) => item)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  ingredientTag(item: string) {
    Row() {
      // U2：待选/已选占用同一个 14vp 槽位，用 opacity 切换，尺寸不变 → 不会重排。
      // 未选中：空心圆圈（一眼看出可点）；选中：白色对勾（更有确认感）。
      Stack() {
        Circle()
          .width(12)
          .height(12)
          .fill(Color.Transparent)
          .stroke($r('app.color.text_light'))
          .strokeWidth(1)
          .opacity(this.selectedIngredients.indexOf(item) >= 0 ? 0 : 1)

        Text('✓')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .opacity(this.selectedIngredients.indexOf(item) >= 0 ? 1 : 0)
      }
      .width(14)
      .height(14)
      .margin({ right: 5 })

      Text(item)
        .fontSize(13)
        .fontColor(this.selectedIngredients.indexOf(item) >= 0 ? Color.White : $r('app.color.text_secondary'))
    }
    .padding({ top: 6, bottom: 6, left: 8, right: 12 })
    .backgroundColor(this.selectedIngredients.indexOf(item) >= 0 ?
      $r('app.color.app_primary') : $r('app.color.card_bg'))
    .borderRadius(16)
    .border({
      width: 1,
      color: this.selectedIngredients.indexOf(item) >= 0 ?
        $r('app.color.app_primary') : $r('app.color.border_default')
    })
    .margin({ right: 8, bottom: 8 })
    .onClick(() => {
      this.toggleIngredient(item);
    })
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
}
