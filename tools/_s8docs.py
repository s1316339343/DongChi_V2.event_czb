#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S8 文档同步：门禁 9→10、E5 3/3、E6 9/13、E3 改口径（省内存而非提速）。"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

n = 0


def patch(path, pairs):
    global n
    t = io.open(path, encoding='utf-8').read()
    for old, new, name in pairs:
        if old not in t:
            raise SystemExit('未命中 %s :: %s' % (path, name))
        t = t.replace(old, new, 1)
        n += 1
        print('  %s : %s' % (path.split('/')[-1], name))
    io.open(path, 'w', encoding='utf-8', newline='\n').write(t)


patch('README.md', [
    ('检查 9 项：无构建产物/签名材料/本地密钥入库、所有 JSON 配置可解析、菜品数据一致（499 ⇄ 499）、',
     '检查 10 项：无构建产物/签名材料/本地密钥入库、所有 JSON 配置可解析、菜品数据一致（499 ⇄ 499）、'
     '无死代码（导出无人用 / 文件无人 import）、', 'README 门禁数量'),

    ('| 长列表虚拟化未覆盖全部 | 收藏页与记录页已改 `List`+`LazyForEach`（配 `BasicDataSource` 数据源）；冰箱页仍是 `Scroll`+`ForEach`（复合栏结构，待设备回归后再改） |',
     '| ~~长列表虚拟化未覆盖全部~~ | **已覆盖 3/3**：收藏页、决策记录页、冰箱页均改为 `List`+`LazyForEach`'
     '（共用 `model/BasicDataSource.ets`）。冰箱页改动未经真机视觉回归，仅编译与自检验证 |', 'README 长列表局限'),

    ('| 顶部返回栏只统一了一半 | 已抽 `PageHeader`（`components/PageHeader.ets`）并用于 6 个同构页面；剩余 7 处保留原实现，'
     '因为含页面特有内容（"全部删除"、三问进度指示）或本身不是返回栏。强行统一会抹平差异，本机无设备无法做',
     '| 顶部返回栏统一 9/13 | `PageHeader` 已支持右侧动作槽，覆盖 6 个同构页 + 收藏页 + 决策记录页（「全部删除」作为动作传入）+ 菜品详情页。'
     '剩余 4 处**有意不统一**：第二/三问是进度指示器、推荐页是「换一批」操作条、冰箱页是复合栏', 'README 返回栏局限'),
])

patch('技术文档.md', [
    ('| `entry/src/main/ets/service/AiTypes.ets` | AI 类型与数值常量（**唯一真源**，门禁第 9 项校验） |',
     '| `entry/src/main/ets/service/AiTypes.ets` | AI 类型与数值常量（**唯一真源**，门禁第 8 项校验） |',
     '技术文档 门禁编号'),

    ('| 长列表虚拟化未覆盖全部 | 收藏/记录页已改 `List`+`LazyForEach`；冰箱页仍是 `Scroll`+`ForEach`（复合栏结构，直接换会打乱嵌套滚动） | 待设备回归后再改 |',
     '| 长列表虚拟化已覆盖 3/3 页 | 收藏页、记录页、冰箱页均为 `List`+`LazyForEach`；共用 `BasicDataSource`。'
     '冰箱页**未在真机做视觉回归**，只有编译与自检为证 | 待真机回归 |', '技术文档 长列表局限'),

    ('| 返回栏只统一了一半 | 已抽 `PageHeader` 用于 6 个同构页面；其余 7 处含页面特有内容（"全部删除"、步骤指示）或本身不是返回栏 | 强行抹平差异会降低可用性 |',
     '| 返回栏统一 9/13 | `PageHeader` 支持右侧动作槽，覆盖 9 页；剩余 4 处（两问进度指示、推荐页操作条、冰箱复合栏）'
     '**有意不统一**——抹平差异会降低可用性 | 剩余 4 处是有意为之 |', '技术文档 返回栏局限'),
])

# 追加 S8 的实测小节（放 3.7 之后会推页，改为在"已知局限"表前插一小段）
t = io.open('技术文档.md', encoding='utf-8').read()
anchor = '## 附录'
block = (
    '### 工程收口的三项实测（S8）\n\n'
    '**① 长列表虚拟化已覆盖 3/3 页**（收藏 / 记录 / 冰箱），共用 `model/BasicDataSource.ets`。\n'
    '**② 返回栏统一 9/13**：`PageHeader` 增加右侧动作槽后，收藏页与决策记录页的「全部删除」也能收进来；'
    '剩余 4 处有意不统一（两问进度指示器、推荐页「换一批」操作条、冰箱复合栏）。\n'
    '**③ 死代码扫描进了门禁**：`tools/scan-dead-code.mjs` 扫 57 个文件 / 98 个导出符号，'
    '本次据此**收回 18 个"只在本文件使用却被 export"的符号**（导出是对外承诺，没人用的承诺就是债）。'
    '扫描器对"框架引用（module.json5 的 Ability）"与"故意公开的 D6 数据位"设了白名单，并作为第 10 项门禁。\n\n'
    '**关于 E3 的一个口径更正（实测推翻了原写法）**：`tools/measure-startup.mjs` 实测 '
    '——全量预构造 499 条详情的**耗时只有 0.15 ms，差异在毫秒以下**，所以"按需构造"**不是提速项**；'
    '它真正省的是**常驻内存约 435 KB**（439.6 KB → 4.2 KB）与"谁负责构造"的职责划分。'
    '文档此前把它归在性能优化里，属于表述不当，已改正。真机冷启动需设备计时（`hdc shell aa start` + hilog），'
    '本机无设备，**不写进本文**。\n\n'
)
if '工程收口的三项实测（S8）' not in t:
    idx = t.rfind('## 附录')
    if idx < 0:
        raise SystemExit('未命中附录锚点')
    t = t[:idx] + block + t[idx:]
    io.open('技术文档.md', 'w', encoding='utf-8', newline='\n').write(t)
    n += 1
    print('  技术文档.md : 追加工程收口实测小节')

print('共 %d 处' % n)
