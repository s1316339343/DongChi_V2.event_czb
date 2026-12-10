#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S8 文档同步（续）：README 返回栏行 + 技术文档两条局限 + 工程收口实测小节。"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

n = 0


def one(path, old, new, name):
    global n
    t = io.open(path, encoding='utf-8').read()
    if old not in t:
        raise SystemExit('未命中 %s :: %s' % (path, name))
    io.open(path, 'w', encoding='utf-8', newline='\n').write(t.replace(old, new, 1))
    n += 1
    print('  %s : %s' % (path.split('/')[-1], name))


one('README.md',
    '| 顶部返回栏只统一了一半 | 已抽 `PageHeader`（`components/PageHeader.ets`）并用于 6 个同构页面；剩余 7 处保留原实现，'
    '因为含页面特有内容（"全部删除"、三步进度指示）或本身不是返回栏。强行统一会抹平差异，本机无设备无法做视觉回归，故保留 |',
    '| 顶部返回栏统一 9/13 | `PageHeader` 已支持右侧动作槽，覆盖 6 个同构页 + 收藏页 + 决策记录页（「全部删除」作为动作传入）'
    '+ 菜品详情页。剩余 4 处**有意不统一**：第二/三问是进度指示器、推荐页是「换一批」操作条、冰箱页是复合栏 |',
    '返回栏覆盖度')

one('技术文档.md',
    '| 长列表虚拟化未覆盖全部 | 收藏/记录页已改 `List`+`LazyForEach`；冰箱页仍是 `Scroll`+`ForEach`（复合栏结构，直接换会打乱嵌套滚动） | 待设备回归后再改 |',
    '| 长列表虚拟化已覆盖 3/3 页 | 收藏页、记录页、冰箱页均为 `List`+`LazyForEach`，共用 `BasicDataSource`；'
    '冰箱页**未在真机做视觉回归**，只有编译与自检为证 | 待真机回归 |',
    '长列表局限')

one('技术文档.md',
    '| 返回栏只统一了一半 | 已抽 `PageHeader` 用于 6 个同构页面；其余 7 处含页面特有内容（"全部删除"、步骤指示）或本身不是返回栏 | 强行抹平差异会降低可用性 |',
    '| 返回栏统一 9/13 | `PageHeader` 支持右侧动作槽，覆盖 9 页；剩余 4 处（两问进度指示、推荐页操作条、冰箱复合栏）**有意不统一** | 抹平差异会降低可用性 |',
    '返回栏局限')

# 工程收口小节
t = io.open('技术文档.md', encoding='utf-8').read()
if '工程收口的三项实测（S8）' not in t:
    block = (
        '### 工程收口的三项实测（S8）\n\n'
        '**① 长列表虚拟化覆盖 3/3 页**（收藏 / 记录 / 冰箱），共用 `model/BasicDataSource.ets`。\n'
        '**② 返回栏统一 9/13**：`PageHeader` 增加右侧动作槽后，收藏页与决策记录页的「全部删除」也能收进来；'
        '剩余 4 处**有意不统一**（两问进度指示器、推荐页「换一批」操作条、冰箱复合栏）。\n'
        '**③ 死代码扫描进了门禁**：`tools/scan-dead-code.mjs` 扫 57 个文件 / 98 个导出符号；据此'
        '**收回 18 个"只在本文件使用却被 export"的符号**——导出是对外承诺，没人用的承诺就是债。'
        '扫描器对框架引用（Ability）与故意公开的 D6 数据位设了白名单，并作为第 10 项门禁。\n\n'
        '**关于 E3 的一处口径更正（实测推翻了原写法）**：`tools/measure-startup.mjs` 实测——'
        '全量预构造 499 条详情的**耗时仅 0.15 ms，差异在毫秒以下**，所以"按需构造"**不是提速项**；'
        '它真正省的是**常驻内存约 435 KB**（439.6 KB → 4.2 KB）与"谁负责构造"的职责划分。'
        '本文此前把它归在性能优化里属表述不当，已改正。真机冷启动需设备计时（`hdc shell aa start` + hilog），'
        '本机无设备，**不写进本文**。\n\n'
    )
    idx = t.rfind('## 附录')
    if idx < 0:
        raise SystemExit('未命中附录锚点')
    t = t[:idx] + block + t[idx:]
    io.open('技术文档.md', 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  技术文档.md : 工程收口实测小节')

print('共 %d 处' % n)
