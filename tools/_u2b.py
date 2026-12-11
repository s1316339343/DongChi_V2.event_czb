#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U2 视觉优化：未选中显示空心圆圈（待选），选中后圆圈变白色对勾。

两者放在同一个 Stack 里、占同一个 14vp 槽位，用 opacity 切换 ——
布局尺寸完全不变，因此既好看又不会重排（不会回到"标签跳行"的老问题）。
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/StepThree.ets'
t = io.open(P, encoding='utf-8').read()

old = """      // U2：✓ 的槽位**固定宽度且始终占位**（未选中时透明），
      // 否则选中后标签会变宽约 13vp，Flex(Wrap) 整行重排，用户看到"标签跳行"。
      Text('✓')
        .fontSize(11)
        .fontColor(Color.White)
        .width(13)
        .textAlign(TextAlign.Center)
        .opacity(this.selectedIngredients.indexOf(item) >= 0 ? 1 : 0)
        .margin({ right: 1 })
"""

new = """      // U2：待选/已选占用同一个 14vp 槽位，用 opacity 切换，尺寸不变 → 不会重排。
      // 未选中：空心圆圈（一眼看出"这是可点的"）；选中：白色对勾（比纯文字更有确认感）。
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
"""

if old not in t:
    raise SystemExit('未命中上次的 ✓ 槽位代码')
t = t.replace(old, new, 1)

# 左侧 padding 由 12 收窄到 8，抵消新增的槽位宽度，整体不再变胖
old2 = """      .padding({ top: 6, bottom: 6, left: 12, right: 12 })
      .backgroundColor(this.selectedIngredients.indexOf(item) >= 0 ?
        $r('app.color.app_primary') : $r('app.color.card_bg'))"""
new2 = """      .padding({ top: 6, bottom: 6, left: 8, right: 12 })
      .backgroundColor(this.selectedIngredients.indexOf(item) >= 0 ?
        $r('app.color.app_primary') : $r('app.color.card_bg'))"""
if old2 not in t:
    raise SystemExit('未命中标签 padding')
t = t.replace(old2, new2, 1)

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

chk = io.open(P, encoding='utf-8').read()
assert 'Circle()' in chk and '.strokeWidth(1)' in chk, '圆圈未写入'
assert '.padding({ top: 6, bottom: 6, left: 8, right: 12 })' in chk, 'padding 未调整'
print('已改为「空心圈 / 白色对勾」双态，槽位 14vp 固定')
