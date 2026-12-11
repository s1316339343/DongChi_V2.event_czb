#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U3：把推荐页顶部四个折叠区搬进「决策详情」全屏面板，推荐页只留一行摘要。

为什么用 bindContentCover 而不是新建路由页：
  四个模块里「补充说明 → 应用 → 重新推荐」需要直接操作推荐页的状态；
  新建路由页要跨页传数据 + 回传，风险高（本轮已经因为基础设施问题反复返工）。
  全屏浮层视觉与交互上就是另一个页面，但状态天然共享。
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/Recommend.ets'
raw = io.open(P, encoding='utf-8').read()
lines = raw.split('\n')

# ---------- 1) 定位要搬走的区块 ----------
start = -1
for i, l in enumerate(lines):
    if '// ===== 补充说明输入' in l:
        start = i
        break
if start < 0:
    raise SystemExit('未找到「补充说明输入」区块')

end = -1
for j in range(start, start + 400):
    if 'this.exFail.length > 0' in lines[j]:
        # 该 if 块之后的结构：找它所在 Column 的收尾（.margin({ left: 16, right: 16, bottom: 12 })）
        for k in range(j, j + 40):
            if '.margin({ left: 16, right: 16, bottom: 12 })' in lines[k]:
                end = k
                break
        break
if end < 0:
    raise SystemExit('未找到区块结尾')

block = lines[start:end + 1]
print('搬走区块：L%d–L%d（%d 行）' % (start + 1, end + 1, len(block)))

# 校验首尾
assert '补充说明' in block[0], '区块首行异常'
assert block[-1].strip().startswith('.margin'), '区块末行异常，实际：' + block[-1].strip()

# ---------- 2) 生成面板 Builder ----------
ind = '        '   # 区块原缩进 6 空格；放进 Column 后整体 +2
shifted = []
for l in block:
    shifted.append(('  ' + l) if l.strip() != '' else l)

panel = [
    '',
    '  /**',
    '   * U3：「决策详情」全屏面板。',
    '   *',
    '   * 内容与原来完全一致（补充说明 / 偏好画像 / 工具调用轨迹 / 为什么是这 3 道），',
    '   * 只是从推荐页顶部搬到这里 —— 推荐页首屏要留给菜品本身。',
    '   */',
    '  @Builder',
    '  decisionDetailPanel() {',
    '    Column() {',
    "      // 面板顶部栏（与其它页同款：顶部留 40vp 避开状态栏）",
    '      Row() {',
    "        Text('‹ 返回')",
    '          .fontSize(15)',
    "          .fontColor('#1A1A1A')",
    '          .width(64)',
    '          .textAlign(TextAlign.Start)',
    '          .onClick(() => {',
    '            this.showDetail = false;',
    '          })',
    '        Column() {',
    "          Text('决策详情')",
    '            .fontSize(17)',
    '            .fontWeight(FontWeight.Medium)',
    "            .fontColor('#1A1A1A')",
    '        }',
    '        .layoutWeight(1)',
    '        .alignItems(HorizontalAlign.Center)',
    "        Text('  ')",
    '          .fontSize(15)',
    '          .width(64)',
    '      }',
    "      .width('100%')",
    '      .margin({ top: 40, bottom: 8 })',
    '      .padding({ left: 12, right: 12 })',
    '      .alignItems(VerticalAlign.Center)',
    '      .onClick(() => {',
    '        this.showDetail = false;',
    '      })',
    '',
    '      Scroll() {',
    '        Column() {',
] + shifted + [
    '        }',
    "        .width('100%')",
    '        .padding({ left: 16, right: 16, bottom: 24 })',
    '        .alignItems(HorizontalAlign.Start)',
    '      }',
    '      .width('100%')',
    '      .layoutWeight(1)',
    '      .align(Alignment.Top)',
    '      .scrollBar(BarState.Off)',
    '    }',
    "    .width('100%')",
    "    .height('100%')",
    "    .backgroundColor($r('app.color.app_bg'))",
    '  }',
    '',
]

# 插到第一个 @Builder（stepDot）之前
ins = -1
for i, l in enumerate(lines):
    if l.strip() == '@Builder' and i > end:
        ins = i
        break
if ins < 0:
    raise SystemExit('未找到插入位置（@Builder）')

# ---------- 3) 用摘要行替换原区块 ----------
summary = [
    '      // U3：四个折叠区已移到「决策详情」全屏面板，首屏只留一行摘要',
    '      if (!this.isLoading && this.dishes.length > 0) {',
    '        Row() {',
    "          Text('🧭')",
    '            .fontSize(14)',
    '',
    "          Text('决策详情')",
    '            .fontSize(13)',
    '            .fontWeight(FontWeight.Medium)',
    "            .fontColor($r('app.color.app_primary'))",
    '            .margin({ left: 6 })',
    '',
    '          Text(this.detailSummary())',
    '            .fontSize(12)',
    "            .fontColor($r('app.color.text_light'))",
    '            .margin({ left: 6 })',
    '            .layoutWeight(1)',
    '            .maxLines(1)',
    '            .textOverflow({ overflow: TextOverflow.Ellipsis })',
    '',
    "          Text('›')",
    '            .fontSize(16)',
    "            .fontColor($r('app.color.text_disabled'))",
    '        }',
    "        .width('100%')",
    '        .padding({ left: 16, right: 16, top: 10, bottom: 10 })',
    '        .margin({ left: 16, right: 16, bottom: 12 })',
    "        .backgroundColor($r('app.color.card_bg'))",
    '        .borderRadius(12)',
    '        .onClick(() => {',
    '          this.showDetail = true;',
    '        })',
    '      }',
]

new_lines = lines[:start] + summary + lines[end + 1:]
# 重新定位插入点（因为行号变了）
ins2 = -1
for i, l in enumerate(new_lines):
    if l.strip() == '@Builder' and i > start:
        ins2 = i
        break
new_lines = new_lines[:ins2] + panel + new_lines[ins2:]
t = '\n'.join(new_lines)

# ---------- 4) 加 @State 与摘要方法 ----------
old_state = '  @State noteExpanded: boolean = false;'
new_state = ('  @State noteExpanded: boolean = false;\n'
             '  /** U3：决策详情面板是否展开 */\n'
             '  @State showDetail: boolean = false;')
if old_state not in t:
    raise SystemExit('未找到 noteExpanded 状态声明')
t = t.replace(old_state, new_state, 1)

old_open = '  // 导航到菜品详情页\n  openTutorial(dish: Dish): void {'
new_open = ('  /** U3：摘要行文字（"5 步工具调用 · 已学习 5 次决策"），尽量短，超长由 UI 省略 */\n'
            '  detailSummary(): string {\n'
            '    const parts: string[] = [];\n'
            "    if (this.toolTraces.length > 0) {\n"
            "      parts.push(this.toolTraces.length + ' 步工具调用');\n"
            '    }\n'
            '    if (this.prefSummary !== null) {\n'
            "      parts.push('已学习 ' + this.prefSummary.totalDecisions + ' 次决策');\n"
            '    }\n'
            '    if (this.userNote.length > 0) {\n'
            "      parts.push('含补充说明');\n"
            '    }\n'
            '    return parts.length === 0 ? \'\' : \'· \' + parts.join(\' · \');\n'
            '  }\n'
            '\n'
            '  // 导航到菜品详情页\n'
            '  openTutorial(dish: Dish): void {')
if old_open not in t:
    raise SystemExit('未找到 openTutorial 方法')
t = t.replace(old_open, new_open, 1)

# ---------- 5) 根容器挂全屏面板 ----------
old_root = """    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }"""
new_root = """    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.app_bg'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    // U3：四个折叠区收进全屏面板；状态共享，所以「补充说明→应用」仍能直接重新推荐
    .bindContentCover($$this.showDetail, () => {
      this.decisionDetailPanel()
    })
  }"""
if old_root not in t:
    raise SystemExit('未找到根容器修饰符')
t = t.replace(old_root, new_root, 1)

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

chk = io.open(P, encoding='utf-8').read()
assert 'decisionDetailPanel()' in chk, '面板未写入'
assert 'bindContentCover' in chk, '浮层未挂载'
assert 'detailSummary()' in chk, '摘要方法未写入'
assert chk.count('// ===== 补充说明输入') == 1, '补充说明区块数量异常'
print('已完成：面板 %d 行、摘要行、bindContentCover' % len(panel))
