#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S5 第 3 步（续）：按真实 6 空格缩进接入提议信息与面板来源显示。"""
import io

P = 'entry/src/main/ets/pages/Recommend.ets'
t = io.open(P, encoding='utf-8').read()
n = 0

# 2) runToolTraces 写入提议信息（6 空格缩进）
old = """      this.toolTraces = res.traces;
      this.toolsDegraded = res.degraded;"""
new = """      this.toolTraces = res.traces;
      this.toolsDegraded = res.degraded;
      // S5：模型提议了几条、有没有被闸门拒掉的，全部如实记下来
      this.toolModelCalls = res.modelCalls === undefined ? 0 : res.modelCalls;
      this.toolRejectNotes = res.rejectNotes === undefined ? [] : res.rejectNotes;
      if (this.toolModelCalls > 0) {
        this.pushEvent('🤖 模型自行决定调用 ' + this.toolModelCalls.toString() + ' 个工具');
      }
      for (const note of this.toolRejectNotes) {
        this.pushEvent('⛔ 提议被闸门拒绝：' + note);
      }"""
if old not in t:
    raise SystemExit('未命中 toolTraces 赋值（6 空格）')
t = t.replace(old, new, 1)
n += 1
print('  runToolTraces 写入提议信息')

# 3) 面板头部（8 空格缩进）
old_head = """              Blank()
              Text(this.toolsDegraded ? '部分降级' : '全部成功')"""
new_head = """              Blank()
              // S5：把"谁决定调的"摆在最显眼处——纯计划与模型决策是两种不同的东西
              Text(this.toolModelCalls > 0
                ? ('模型提议 ' + this.toolModelCalls.toString())
                : '代码计划')
                .fontSize(9)
                .fontColor(this.toolModelCalls > 0 ? '#5B2C6F' : $r('app.color.text_light'))
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor(this.toolModelCalls > 0
                  ? 'rgba(142,68,173,0.12)' : 'rgba(107,114,128,0.10)')
                .borderRadius(8)
                .margin({ right: 6 })
              Text(this.toolsDegraded ? '部分降级' : '全部成功')"""
if old_head not in t:
    raise SystemExit('未命中面板头部')
t = t.replace(old_head, new_head, 1)
n += 1
print('  面板头部显示来源')

# 4) 每条轨迹加来源标记
old_row = """                Text(t.tool)
                  .fontSize(10)
                  .fontColor($r('app.color.text_light'))
                  .width(88)"""
new_row = """                Text(t.by === 'model' ? '🤖' : '·')
                  .fontSize(9)
                  .width(12)
                Text(t.tool)
                  .fontSize(10)
                  .fontColor($r('app.color.text_light'))
                  .width(78)"""
if old_row not in t:
    raise SystemExit('未命中轨迹行')
t = t.replace(old_row, new_row, 1)
n += 1
print('  轨迹行加来源标记')

io.open(P, 'w', encoding='utf-8', newline='\n').write(t)

# 落地断言
check = io.open(P, encoding='utf-8').read()
assert 'toolModelCalls' in check and 't.by === ' in check, '改动未写入'
print('共 %d 处（已回读校验）' % n)
