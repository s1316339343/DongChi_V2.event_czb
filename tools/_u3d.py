#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U3d：详情页改为"进入即全部展开、不可收起"。

既然四个模块已经搬到独立视图，再让用户点两次「展开」才看到内容是多余交互。
做法：
  1) 进入详情视图时，把 noteExpanded / showExplain 置为 true；
  2) 详情视图内不再显示「展开 / 收起」字样；
  3) 详情视图内点击标题不再切换折叠状态（否则点了会莫名收起）；
  4) 内容显示条件加 `|| this.showDetail` 兜底，保证详情视图下一定展开。
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/Recommend.ets'
t = io.open(P, encoding='utf-8').read()
n = 0


def rep(old, new, name):
    global t, n
    if old not in t:
        raise SystemExit('未命中：' + name)
    t = t.replace(old, new, 1)
    n += 1
    print('  ok: ' + name)


# 1) 进入详情视图时全部展开
rep("""          .onClick(() => {
            this.showDetail = true;
          })""",
    """          .onClick(() => {
            this.showDetail = true;
            // U3d：详情视图不需要用户再点一次「展开」，进入即全部展开
            this.noteExpanded = true;
            this.showExplain = true;
          })""",
    '进入即展开')

# 2) 补充说明：标题不再随状态变化；不显示展开/收起
rep("""          Text(this.noteExpanded ? '补充说明（帮你推荐得更准）' : '补充说明')""",
    """          Text('补充说明（帮你推荐得更准）')""",
    '补充说明标题固定')

rep("""            Blank()
            Text(this.noteExpanded ? '收起' : '展开')
              .fontSize(12)
              .fontColor($r('app.color.app_primary'))
          }""",
    """          }""",
    '去掉补充说明的展开/收起')

# 3) 补充说明：详情视图下点击标题不切折叠
rep("""          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.noteExpanded = !this.noteExpanded;
          })""",
    """          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            // U3d：详情视图固定展开，点击不再切换
            if (!this.showDetail) {
              this.noteExpanded = !this.noteExpanded;
            }
          })""",
    '补充说明点击不折叠')

rep("""          if (this.noteExpanded) {
            TextInput({""",
    """          if (this.noteExpanded || this.showDetail) {
            TextInput({""",
    '补充说明内容兜底展开')

# 4) 为什么是这 3 道：同样处理
rep("""          Text(this.showExplain ? '收起' : '展开')""",
    """          Text('')""",
    '去掉漏斗的展开/收起')

rep("""          .onClick(() => {
            this.showExplain = !this.showExplain;
          })""",
    """          .onClick(() => {
            // U3d：详情视图固定展开，点击不再切换
            if (!this.showDetail) {
              this.showExplain = !this.showExplain;
            }
          })""",
    '漏斗点击不折叠')

rep("""        if (this.showExplain) {
          Column() {""",
    """        if (this.showExplain || this.showDetail) {
          Column() {""",
    '漏斗内容兜底展开')

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)
print('共 %d 处' % n)
