#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S8 第 1 步：冰箱页 Scroll+ForEach → List+LazyForEach（E5 最后一页）。"""
import io
import sys

sys.stdout.reconfigure(encoding='utf-8')

P = 'entry/src/main/ets/pages/FridgePage.ets'
t = io.open(P, encoding='utf-8').read()
n = 0


def rep(old, new, name):
    global t, n
    if old not in t:
        raise SystemExit('未命中：' + name)
    t = t.replace(old, new, 1)
    n += 1
    print('  ok: ' + name)


# 1) import
if 'BasicDataSource' not in t:
    idx = t.rfind('\nimport ')
    line_end = t.find('\n', idx + 1)
    t = t[:line_end + 1] + "import { BasicDataSource } from '../model/BasicDataSource';\n" + t[line_end + 1:]
    n += 1
    print('  ok: import BasicDataSource')

# 2) 数据源成员
rep("  @State fridges: FridgeInfo[] = [];",
    "  @State fridges: FridgeInfo[] = [];\n"
    "  /** S8：LazyForEach 数据源（冰箱数量通常个位数，但保持与收藏/记录页同一写法） */\n"
    "  private fridgeSource: BasicDataSource<FridgeInfo> = new BasicDataSource<FridgeInfo>();",
    '数据源成员')

# 3) 列表容器
rep("""          // 冰箱列表
          Scroll() {
            Column() {
              ForEach(this.fridges, (fridge: FridgeInfo, index: number) => {
                this.fridgeCard(fridge, index)
              }, (fridge: FridgeInfo) => String(fridge.id))
            }
            .width('100%')
            .padding({ left: 20, right: 20, bottom: 100 })
          }
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)
          .width('100%')""",
    """          // 冰箱列表（S8：Scroll+ForEach → List+LazyForEach，与收藏/记录页同口径）
          List() {
            LazyForEach(this.fridgeSource, (fridge: FridgeInfo, index: number) => {
              ListItem() {
                this.fridgeCard(fridge, index)
              }
            }, (fridge: FridgeInfo) => String(fridge.id))
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 100 })
          .edgeEffect(EdgeEffect.Spring)
          .layoutWeight(1)""",
    '列表容器')

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

# 4) 每次 fridges 赋值后同步数据源（找所有 `this.fridges = ` 赋值点）
t = io.open(P, encoding='utf-8').read()
import re
assigns = re.findall(r'^(\s*)this\.fridges = ([^;]+);', t, flags=re.M)
print('  发现 fridges 赋值点 %d 处' % len(assigns))
for ind, expr in assigns:
    old = '%sthis.fridges = %s;' % (ind, expr)
    new = old + '\n%s%s' % (ind, 'this.fridgeSource.reload(this.fridges);')
    if 'fridgeSource.reload' in t.split(old)[1][:120] if old in t else False:
        continue
    if old in t:
        t = t.replace(old, new, 1)
        n += 1
        print('  ok: 同步数据源 → %s' % expr.strip()[:40])

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)
chk = io.open(P, encoding='utf-8').read()
assert 'LazyForEach(this.fridgeSource' in chk, '列表未替换'
assert 'fridgeSource.reload' in chk, '数据源未同步'
print('共 %d 处（已回读校验）' % n)
