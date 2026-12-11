#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U5b：三处返回栏问题一起修。

1) 第一问：返回按钮看不见 —— 外层 Stack 没有 top margin，按钮落到状态栏下面；
2) 推荐页：返回点了没反应 —— Stack 里 Row 声明在按钮之后，覆盖了按钮的触摸区域；
3) 冰箱页：顶部栏样式与收藏页不一致 —— 改为与收藏页同一套写法。

统一采用已在真机验证的写法（U1 那套）：
    Row {
      Text('‹ 返回').width(72).textAlign(Start)
      Column { 标题 }.layoutWeight(1).alignItems(Center)
      右侧 72（动作或占位）
    }
    .width('100%') .margin({ top: 40 }) .padding({ left: 12, right: 12 })
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

n = 0


def splice(path, start_pred, end_after, new_block, name):
    """按谓词定位起止行，整段替换"""
    global n
    lines = io.open(path, encoding='utf-8').read().split('\n')
    start = -1
    for i, l in enumerate(lines):
        if start_pred(l):
            start = i
            break
    if start < 0:
        print('  ⚠️ 未找到起点：' + name)
        return
    end = -1
    for j in range(start, min(start + 120, len(lines))):
        if end_after(lines[j]):
            end = j
            break
    if end < 0:
        print('  ⚠️ 未找到终点：' + name)
        return
    lines[start:end + 1] = new_block
    io.open(path, 'w', encoding='utf-8', newline='\n').write('\n'.join(lines))
    n += 1
    print('  ok: %s（L%d–L%d）' % (name, start + 1, end + 1))


# ---------- 1) 推荐页标题行 ----------
REC = 'entry/src/main/ets/pages/Recommend.ets'
rec_block = """      // 标题行（U5b：左侧返回 + 中间标题居中 + 右侧语音按钮，左右等宽保证标题不偏）
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor('#1A1A1A')
          .width(72)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

        Column() {
          Text('AI 为你精选推荐')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        if (!this.isLoading && this.dishes.length > 0) {
          Text(this.ttsSpeaking ? '🔊' : '🔈')
            .fontSize(24)
            .width(72)
            .textAlign(TextAlign.End)
            .onClick(async () => {
              await this.toggleTts();
            })
        } else {
          Text('  ')
            .fontSize(15)
            .width(72)
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)"""

splice(REC,
       lambda l: '标题 + 语音播报按钮（U5' in l,
       lambda l: l.strip() == ".width('100%')" and 'justifyContent' not in l,
       rec_block,
       '推荐页标题行')

# ---------- 2) 第一问进度条行 ----------
STEP = 'entry/src/main/ets/pages/StepOne.ets'
step_block = """      // 顶部进度条行（U5b：左侧返回 + 中间进度点居中，左右等宽保证不偏）
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor('#1A1A1A')
          .width(72)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

        Column() {
          Row() {
            this.stepDot(0, true)
            this.stepLine(true)
            this.stepDot(1, false)
            this.stepLine(false)
            this.stepDot(2, false)
          }
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        Text('  ')
          .fontSize(15)
          .width(72)
      }
      .width('100%')
      .margin({ top: 40, bottom: 20 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)"""

splice(STEP,
       lambda l: '顶部进度条（U5' in l,
       lambda l: l.strip() == ".width('100%')",
       step_block,
       '第一问进度条行')

# ---------- 3) 冰箱页顶部栏改成收藏页样式 ----------
FRIDGE = 'entry/src/main/ets/pages/FridgePage.ets'
fridge_block = """      // ===== 顶部导航栏（U5b：与收藏页同一套样式）=====
      Row() {
        Text('‹ 返回')
          .fontSize(15)
          .fontColor('#1A1A1A')
          .width(72)
          .textAlign(TextAlign.Start)
          .onClick(() => {
            if (FridgeState.triggerMode) {
              FridgeState.triggerMode = false;
            }
            this.getUIContext().getRouter().back();
          })

        Column() {
          Text(FridgeState.triggerMode ? '选择冰箱' : '我的冰箱')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor('#1A1A1A')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        if (this.savedName && this.showSavedTip) {
          Text('已保存')
            .fontSize(13)
            .width(72)
            .textAlign(TextAlign.End)
            .fontColor($r('app.color.app_primary'))
        } else if (this.fridges.length > 0) {
          Text('全部删除')
            .fontSize(13)
            .width(72)
            .textAlign(TextAlign.End)
            .fontColor('#C62828')
            .onClick(() => {
              this.confirmDeleteAll();
            })
        } else {
          Text('  ')
            .fontSize(15)
            .width(72)
        }
      }
      .width('100%')
      .margin({ top: 40 })
      .padding({ left: 12, right: 12 })
      .alignItems(VerticalAlign.Center)"""

splice(FRIDGE,
       lambda l: '===== 顶部导航栏 =====' in l,
       lambda l: l.strip() == '.alignItems(VerticalAlign.Center)' and 'top: 40' in ''.join([]) or False,
       fridge_block,
       '冰箱页顶部栏')

print('共 %d 处' % n)
