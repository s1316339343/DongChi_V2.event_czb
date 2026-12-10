#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""U1：把 PageHeader 组件回退为**每页内联头部**。

为什么不再修组件
--------------
组件在真机上"渲染成空"（8 页失去返回入口），而编译与 11 项自检全绿——说明没有反馈闭环时，
"再造一个组件"的每次尝试都要消耗你一轮真机验证。
而 第二问 / 第三问 / 首页 用的是**内联头部**，真机渲染正常 —— 这是已被证明可行的路径。

所以：牺牲"统一组件"，换"一定能显示"。等以后有稳定的设备回归手段，再抽组件。
"""
import io
import re
import sys

sys.stdout.reconfigure(encoding='utf-8')

# 内联头部模板（缩进由调用点继承）
def header(ind, title, extra_right='', has_extra=False):
    lines = [
        '%sRow() {' % ind,
        "%s  Text('‹ 返回')" % ind,
        '%s    .fontSize(16)' % ind,
        "%s    .fontColor('#1A1A1A')" % ind,
        '%s    .padding({ left: 4, right: 12, top: 8, bottom: 8 })' % ind,
        '%s    .onClick(() => {' % ind,
        '%s      this.getUIContext().getRouter().back();' % ind,
        '%s    })' % ind,
        '%s  Blank()' % ind,
        '%s  Text(\'%s\')' % (ind, title),
        '%s    .fontSize(17)' % ind,
        '%s    .fontWeight(FontWeight.Medium)' % ind,
        "%s    .fontColor('#1A1A1A')" % ind,
        '%s  Blank()' % ind,
    ]
    if has_extra:
        lines += extra_right.split('\n')
    else:
        lines += [
            '%s  // 右侧等宽占位，保证标题真正居中' % ind,
            '%s  Row().width(56).height(40)' % ind,
        ]
    lines += [
        '%s}' % ind,
        "%s.width('100%')" % ind,
        '%s.height(48)' % ind,
        '%s.padding({ left: 12, right: 12 })' % ind,
    ]
    return '\n'.join(lines)


def dotted(ind):
    """右侧「全部删除」动作：用与左侧等宽的固定宽度保证标题居中"""
    return ('%s  // 右侧动作：固定宽度，保证标题居中\n'
            '%s  Row() {\n'
            "%s    Text('全部删除')\n"
            '%s      .fontSize(13)\n'
            "%s      .fontColor('#C62828')\n"
            '%s      .padding({ left: 8, right: 4, top: 8, bottom: 8 })\n'
            '%s      .onClick(() => {\n'
            '%s        this.%s();\n'
            '%s      })\n'
            '%s  }\n'
            '%s  .width(56)\n'
            '%s  .justifyContent(FlexAlign.End)') % (ind, ind, ind, ind, ind, ind, ind, ind, '', ind, ind, ind)


n = 0
PAGES = 'entry/src/main/ets/pages'

# 1) 六个只带标题的页面
SIMPLE = [
    ('AiSettings.ets', 'AI 能力设置'),
    ('DietDashboard.ets', '我的饮食统计仪表盘'),
    ('Profile.ets', '我的'),
    ('ProfileDetail.ets', '个人资料'),
    ('ShoppingList.ets', '购物清单'),
    ('FridgeEditPage.ets', '勾选放入冰箱的食材'),
]
for fname, title in SIMPLE:
    p = '%s/%s' % (PAGES, fname)
    t = io.open(p, encoding='utf-8').read()
    m = re.search(r"^(\s*)PageHeader\(\{ title: '[^']*' \}\)\n", t, re.M)
    if not m:
        print('  ⚠️ 未命中 PageHeader 调用：' + fname)
        continue
    ind = m.group(1)
    t = t[:m.start()] + header(ind, title) + '\n' + t[m.end():]
    io.open(p, 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  ok: %s 内联头部（%s）' % (fname, title))

# 2) 收藏 / 决策记录：带「全部删除」
for fname, title, method in [
    ('Favorites.ets', '我的收藏', 'confirmRemoveAll'),
    ('DecisionRecords.ets', '我的决策记录', 'confirmDeleteAll'),
]:
    p = '%s/%s' % (PAGES, fname)
    t = io.open(p, encoding='utf-8').read()
    m = re.search(r"^(\s*)PageHeader\(\{[\s\S]*?\n\s*\}\) \{\n[\s\S]*?\n\s*\}\n", t, re.M)
    if not m:
        print('  ⚠️ 未命中带动作的 PageHeader：' + fname)
        continue
    ind = m.group(1)
    t = t[:m.start()] + header(ind, title, dotted(ind) % (method,), True) + '\n' + t[m.end():]
    io.open(p, 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  ok: %s 内联头部 + 全部删除' % fname)

# 3) 菜品详情：自己的一行
p = '%s/DishDetail.ets' % PAGES
t = io.open(p, encoding='utf-8').read()
m = re.search(r"^(\s*)PageHeader\(\{ title: '' \}\)\n", t, re.M)
if m:
    ind = m.group(1)
    t = t[:m.start()] + header(ind, '菜品详情') + '\n' + t[m.end():]
    io.open(p, 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  ok: DishDetail 内联头部')

# 4) 移除所有 PageHeader 引用
for f in __import__('os').listdir(PAGES):
    if not f.endswith('.ets'):
        continue
    p = '%s/%s' % (PAGES, f)
    t = io.open(p, encoding='utf-8').read()
    if "from '../components/PageHeader'" in t:
        t = re.sub(r"^import \{ PageHeader \} from '\.\./components/PageHeader';\n", '', t, flags=re.M)
        io.open(p, 'w', encoding='utf-8', newline='\n').write(t)
        n += 1
        print('  ok: %s 移除 import' % f)

print('共 %d 处' % n)
