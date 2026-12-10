#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U1d：只改「我的」一个页面，去掉 Blank()，改用第二问已验证的写法。

为什么要单页隔离
--------------
U1c 改 9 页后装上白屏 —— 但白屏是"我用 --bundle 打了别的包名的包、污染了增量缓存"造成的，
所以 U1c 的写法**其实从未被公平测过**。在拿到可靠证据前，一次只动一个页面：
这次只改 Profile.ets，其余 8 页保持 U1 状态。
"""
import io
import re
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/Profile.ets'
t = io.open(P, encoding='utf-8').read()

lines = t.split('\n')
start = -1
for i, l in enumerate(lines):
    if l.strip() == 'Row() {' and i + 1 < len(lines) and lines[i + 1].strip().startswith("Text('‹ 返回')"):
        start = i
        break
if start < 0:
    raise SystemExit('未找到当前的头部 Row')

end = -1
for j in range(start, min(start + 40, len(lines))):
    if '.padding({ left: 12, right: 12 })' in lines[j]:
        end = j
        break
if end < 0:
    raise SystemExit('未找到头部结束行')

ind = lines[start][:len(lines[start]) - len(lines[start].lstrip())]
new = [
    ind + '// U1d：不用 Blank()；左右各留固定 64vp，标题用 layoutWeight 占中间（与第二问同款）',
    ind + 'Row() {',
    ind + "  Text('‹ 返回')",
    ind + '    .fontSize(15)',
    ind + "    .fontColor('#1A1A1A')",
    ind + '    .width(64)',
    ind + '    .textAlign(TextAlign.Start)',
    ind + '    .padding({ top: 10, bottom: 10 })',
    ind + '    .onClick(() => {',
    ind + '      this.getUIContext().getRouter().back();',
    ind + '    })',
    ind + '  Column() {',
    ind + "    Text('我的')",
    ind + '      .fontSize(17)',
    ind + '      .fontWeight(FontWeight.Medium)',
    ind + "      .fontColor('#1A1A1A')",
    ind + '  }',
    ind + '  .layoutWeight(1)',
    ind + '  .alignItems(HorizontalAlign.Center)',
    ind + "  Text('  ')",
    ind + '    .fontSize(15)',
    ind + '    .width(64)',
    ind + '}',
    ind + ".width('100%')",
    ind + '.height(52)',
    ind + '.padding({ left: 12, right: 12 })',
    ind + '.alignItems(VerticalAlign.Center)',
]
lines[start:end + 1] = new
t = '\n'.join(lines)

# 版本标记改成 U1d，便于一眼区分
t = t.replace("this.menuItem('📖', '关于懂吃', 'v2.0.0', () => {",
              "this.menuItem('📖', '关于懂吃', 'v2.0.1 · 构建 U1d', () => {", 1)

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

chk = io.open(P, encoding='utf-8').read()
assert "构建 U1d" in chk, '版本标记未写入'
seg = chk[chk.index('// U1d'):]
assert 'Blank()' not in seg[:len(seg) // 6], '头部仍含 Blank'
print('已只改 Profile.ets：头部去 Blank()、版本标记 U1d')
