#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
build-eval-poster.py — 把评测结果画成一张 16:9 一页图（A10）

为什么单独做一张图而不是塞进 PDF
-----------------------------
1. PDF 已经 30 页顶格，塞不进去；
2. 视频里一张 16:9 整页图比 PDF 内页好用：可全屏、不用缩放、不用翻页；
3. 评委在手机上看 PDF 时宽表格常要横向拖动——图不会。

版面分区（1920×1080，缩到一半 960×540 仍可读）
-------------------------------------------
  ├ 标题区            y    0–132
  ├ 主表（三方案）     y  160–430   x  64–1324
  ├ 配对检验（4 行）   y  470–700   x  64–1324
  ├ 三个大字结论       y  740–930   x  64–1324（三栏）
  ├ 右侧结论卡 ×3      y  160–700   x 1364–1856
  └ 复跑方式           y  962–1080

数据来源全部标注：主表取自 S14（60 场景 × 3 轮），配对检验取自 run3（40 场景口径）——
两块数字来自不同批次，混标会误导，所以分别注明。
"""
import os
from PIL import Image, ImageDraw, ImageFont

W, H = 1920, 1080
BG = (250, 250, 252)
INK = (26, 26, 26)
MUTED = (110, 118, 128)
ACCENT = (255, 107, 53)
GREEN = (46, 125, 50)
AMBER = (184, 134, 11)
RED = (198, 40, 40)
LINE = (226, 230, 236)
CARD = (255, 255, 255)
HILITE = (255, 243, 224)

FONT_PATH = r'C:\Windows\Fonts\msyh.ttc'
MONO_PATH = r'C:\Windows\Fonts\consola.ttf'


def f(size, bold=False, mono=False):
    if mono:
        return ImageFont.truetype(MONO_PATH, size)
    try:
        return ImageFont.truetype(FONT_PATH, size, index=1 if bold else 0)
    except Exception:
        return ImageFont.truetype(FONT_PATH, size)


img = Image.new('RGB', (W, H), BG)
d = ImageDraw.Draw(img)

# ---------------- 标题 ----------------
d.rectangle([0, 0, W, 132], fill=CARD)
d.rectangle([0, 130, W, 132], fill=LINE)
d.text((64, 28), '懂吃 · 评测实证', font=f(46, True), fill=INK)
d.text((64, 88), '60 个固定场景（40 条含 120 条人工标注 + 20 条真实用户条件）× 3 个方案　｜　一条命令可复跑',
       font=f(22), fill=MUTED)
d.rectangle([W - 268, 46, W - 64, 54], fill=ACCENT)
d.text((W - 268, 64), 'evaluation matrix', font=f(20, mono=True), fill=MUTED)

# ---------------- 主表 ----------------
TX, TY = 64, 158
COLW = [214, 148, 152, 158, 148, 118, 128, 158]
HEAD = ['方案', 'recall@3', '候选覆盖率', '至少命中 1 道', '平均形态数', '违反率', '幻觉率', 'P50 延迟']
ROWS = [
    ('纯规则（本地打分）', '0.133', '0.258', '25%', '2.30', '0.0%', '0.0%', '1ms', INK),
    ('规则 + 云端重排', '0.083', '0.258', '20%', '2.71', '0.0%', '0.0%', '1079ms', INK),
    ('一次裸调用模型', '0.017', '—', '5%', '2.03', '1.1%', '52.2%', '950ms', AMBER),
]
TABLE_W = sum(COLW)
ROW_H = 74

x = TX
for i, h in enumerate(HEAD):
    d.text((x, TY), h, font=f(20, True), fill=MUTED)
    x += COLW[i]
d.line([TX, TY + 32, TX + TABLE_W, TY + 32], fill=LINE, width=2)

for r, row in enumerate(ROWS):
    y = TY + 44 + r * ROW_H
    x = TX
    for c, cell in enumerate(row[:8]):
        if c in (5, 6) and cell not in ('0.0%', '—'):
            d.rectangle([x - 8, y - 4, x + COLW[c] - 26, y + 34], fill=HILITE)
        d.text((x, y), cell, font=(f(24, True) if c == 0 else f(24, mono=True)), fill=row[8])
        x += COLW[c]
    if r < len(ROWS) - 1:
        d.line([TX, y + 50, TX + TABLE_W, y + 50], fill=LINE, width=1)

d.text((TX, TY + 44 + len(ROWS) * ROW_H + 2),
       '取自 S14（60 场景 × 3 轮，新形态口径）；幻觉率 = 返回菜名不在候选集合内的比例',
       font=f(18), fill=MUTED)

# ---------------- 配对检验 ----------------
PY = 470
d.text((TX, PY), '四个配对检验（逐场景比高低，符号检验 p=0.5）', font=f(22, True), fill=INK)
PW = [430, 150, 130, 150, 300]
PH = ['对比', '不一致局数', '胜负', 'p 值', '判定']
PT = [
    ('规则：原始顺序 vs 中性顺序', '9', '9 : 0', '0.0039', '显著依赖文件顺序', RED),
    ('重排：原始顺序 vs 中性顺序', '4', '1 : 3', '0.625', '不敏感（好）', GREEN),
    ('原始顺序下 规则 vs 重排', '10', '8 : 2', '0.109', '不显著', MUTED),
    ('中性顺序下 规则 vs 重排', '6', '0 : 6', '0.031', '重排更好', GREEN),
]
x = TX
for i, h in enumerate(PH):
    d.text((x, PY + 40), h, font=f(19, True), fill=MUTED)
    x += PW[i]
d.line([TX, PY + 68, TX + sum(PW), PY + 68], fill=LINE, width=1)
for r, row in enumerate(PT):
    y = PY + 78 + r * 44
    x = TX
    for c, cell in enumerate(row[:5]):
        # 判定列是中文，必须用 CJK 字体；等宽字体（Consola）没有中文字形，会渲染成方块
        cell_font = f(20, mono=True) if c in (1, 2, 3) else f(20)
        d.text((x, y), cell, font=cell_font,
               fill=row[5] if c == 4 else INK)
        x += PW[c]

# ---------------- 三个大字结论 ----------------
SY = 742
stats = [
    ('52.2% → 0.0%', '裸调用幻觉率 → 加候选白名单闸门后', ACCENT),
    ('0.017 → 0.133', '裸调用 recall@3 → 带检索的方案', GREEN),
    ('0.13 → 0.95', '模板理由 → 模型理由（机器判定）', INK),
]
colw = 420
for i, (big, desc, color) in enumerate(stats):
    x = TX + i * colw
    d.rounded_rectangle([x, SY, x + colw - 24, SY + 168], radius=14, fill=CARD, outline=LINE, width=2)
    d.text((x + 24, SY + 22), big, font=f(40, True, mono=True), fill=color)
    # 描述按宽度折行
    line, lines = '', []
    for ch in desc:
        if d.textlength(line + ch, font=f(19)) > colw - 72:
            lines.append(line)
            line = ch
        else:
            line += ch
    lines.append(line)
    for j, ln in enumerate(lines):
        d.text((x + 24, SY + 82 + j * 26), ln, font=f(19), fill=MUTED)

# ---------------- 右侧结论卡 ----------------
CX, CW = 1364, 492
cards = [
    ('命中率：AI 没有优势', GREEN,
     '规则 0.133 ＞ 重排 0.083，配对检验 p=0.109 不显著。本文从不宣称"AI 让推荐更准"。'),
    ('幻觉：三层架构压到 0', ACCENT,
     '裸调用 52.2%；加候选白名单闸门后重排为 0.0%。不是提示词写得好，是模型看不到候选外的菜。'),
    ('可解释性：AI 的增量', RED,
     '理由引用用户具体处境：模板 0.13 → 模型 0.95（S14 机器判定，60 场景 × 3 轮）。'),
]
cy = 158
for title, color, body in cards:
    h = 240
    d.rounded_rectangle([CX, cy, CX + CW, cy + h], radius=16, fill=CARD, outline=LINE, width=2)
    d.rectangle([CX, cy, CX + 7, cy + h], fill=color)
    d.text((CX + 28, cy + 20), title, font=f(23, True), fill=color)
    line, lines = '', []
    for ch in body:
        if d.textlength(line + ch, font=f(20)) > CW - 60:
            lines.append(line)
            line = ch
        else:
            line += ch
    lines.append(line)
    for i, ln in enumerate(lines):
        d.text((CX + 28, cy + 62 + i * 30), ln, font=f(20), fill=INK)
    cy += h + 22

# ---------------- 底部 ----------------
d.rectangle([0, H - 118, W, H], fill=CARD)
d.line([0, H - 118, W, H - 118], fill=LINE, width=2)
d.text((64, H - 96), '可复跑：', font=f(20, True), fill=INK)
d.text((172, H - 96), 'node tools/eval/run.mjs --arms rule,rerank,llm --repeat 3 --tag poster',
       font=f(20, mono=True), fill=INK)
d.text((64, H - 60),
       '归档：tools/eval/results/20261210051205-s14-60scenes-3rep.md（主表）　｜　'
       '2026-12-05-run3-fixed-3rep.md（配对检验，40 场景口径）',
       font=f(18), fill=MUTED)
d.text((W - 452, H - 60), '规则臂与覆盖率无需 API Key', font=f(18), fill=MUTED)

out = os.path.join('docs', 'eval-matrix-16x9.png')
os.makedirs('docs', exist_ok=True)
img.save(out, 'PNG')
print('已写出 ' + out + '（%d×%d）' % (W, H))
