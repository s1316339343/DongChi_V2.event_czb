#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U1f：头部加 top:40 的 margin（第二问同款），避开状态栏；去掉 U1e 诊断色条。

证据：第二问头部 Row 的修饰符是
    .width('100%').margin({ top: 40, bottom: 20 }).padding({ left: 20, right: 20 })
那 40vp 就是给状态栏让位。我此前的头部没有 top margin，于是被状态栏压住；
换到状态栏更矮/半透明的设备上才露出半截文字。
"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/Profile.ets'
t = io.open(P, encoding='utf-8').read()
lines = t.split('\n')

start = -1
for i, l in enumerate(lines):
    if '// U1e 诊断' in l:
        start = i
        break
if start < 0:
    raise SystemExit('未找到 U1e 诊断块')
end = -1
for j in range(start, start + 50):
    if lines[j].strip() == ".width('100%')" and j + 1 < len(lines) and lines[j + 1].strip() == '}':
        end = j + 1
        break
if end < 0:
    raise SystemExit('未找到诊断块结尾')

ind = lines[start][:len(lines[start]) - len(lines[start].lstrip())]
new = [
    ind + '// U1f：与第二问一致 —— 顶部留 40vp 避开状态栏（此前没有，头部被状态栏压住）',
    ind + 'Row() {',
    ind + "  Text('‹ 返回')",
    ind + '    .fontSize(15)',
    ind + "    .fontColor('#1A1A1A')",
    ind + '    .width(64)',
    ind + '    .textAlign(TextAlign.Start)',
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
    ind + '.margin({ top: 40, bottom: 8 })',
    ind + '.padding({ left: 12, right: 12 })',
    ind + '.alignItems(VerticalAlign.Center)',
]
lines[start:end + 1] = new
t = '\n'.join(lines)
t = t.replace("'v2.0.1 · 构建 U1d'", "'v2.0.1 · 构建 U1f'", 1)
io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

chk = io.open(P, encoding='utf-8').read()
assert '.margin({ top: 40, bottom: 8 })' in chk, 'margin 未写入'
assert '构建 U1f' in chk, '标记未写入'
assert 'FF6B35' not in chk, '诊断色条未删除'
print('已改为 U1f：头部 top margin 40，诊断色条已移除')
