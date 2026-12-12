#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""生成 App 图标与功能图标（纯代码绘制，可复现，不依赖任何网图）。

产物：
  entry/src/main/resources/base/media/background.png   1024² 圆角方形主色渐变底
  entry/src/main/resources/base/media/foreground.png   1024² 透明底 + 白色碗筷图形（系统按安全区裁切）
  entry/src/main/resources/base/media/startIcon.png    1024² RGBA 圆角（修掉原来"直角橙方块"）
  entry/src/main/resources/base/media/ic_qa.png         96²  三问（对话气泡 + 三点）
  entry/src/main/resources/base/media/ic_compare.png    96²  自己做 vs 外卖（天平）
  entry/src/main/resources/base/media/ic_search.png     96²  一键去搜（放大镜）

为什么用代码画：
  没有设计资源时，"从网上找图"会有版权与风格不一致问题；代码绘制可复现、可改色、无版权风险。
  全部 4× 超采样后缩放，保证边缘平滑。
"""
import io
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.stdout.reconfigure(encoding='utf-8')

MEDIA = 'entry/src/main/resources/base/media'
SS = 4  # 超采样倍数

BRAND = (255, 107, 53)      # #FF6B35
BRAND_DARK = (232, 82, 28)  # 渐变下沿
WHITE = (255, 255, 255, 255)


def gradient_square(size, top=BRAND, bottom=BRAND_DARK):
    """竖向渐变（对角方向更有层次）"""
    img = Image.new('RGB', (size, size), top)
    d = ImageDraw.Draw(img)
    for y in range(size):
        t = y / max(1, size - 1)
        # 轻微的对角感：x 方向再做一次微调
        for_x = lambda x: t * 0.85 + (x / max(1, size - 1)) * 0.15
        # 逐行画（用两条端点插值）
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        d.line([(0, y), (size, y)], fill=c)
    return img


def bowl_glyph(draw, cx, cy, w, color=WHITE, lw=None):
    """画一个「碗 + 筷子 + 热气」的图形，w 为碗口宽度"""
    lw = lw or max(6, w // 26)
    half = w // 2
    rim_h = int(w * 0.16)

    # 碗体：下半椭圆
    body_h = int(w * 0.46)
    bbox = [cx - half, cy - rim_h, cx + half, cy + body_h]
    draw.pieslice(bbox, start=0, end=180, fill=color)

    # 碗口：细长椭圆（盖住 pieslice 的直边，视觉更像碗沿）
    draw.ellipse([cx - half, cy - rim_h - lw // 2, cx + half, cy + rim_h - lw // 2], fill=color)

    # 碗沿高光（比碗体略亮，制造厚度）
    draw.ellipse([cx - half + lw, cy - rim_h + lw, cx + half - lw, cy + rim_h - lw], fill=(255, 255, 255, 235))

    # 筷子：两根斜线，从碗口右上伸出
    stick_len = int(w * 1.05)
    for i, off in enumerate((-int(w * 0.17), int(w * 0.05))):
        x0 = cx + half - int(w * 0.20) + off
        y0 = cy + int(w * 0.02) + (0 if i == 0 else int(w * 0.03))
        x1 = x0 + int(stick_len * 0.52)
        y1 = y0 - int(stick_len * 0.70)
        draw.line([(x0, y0), (x1, y1)], fill=color, width=max(4, lw - 4))

    # 热气：三条向上弯的小弧
    for i, dx in enumerate((-int(w * 0.26), 0, int(w * 0.26))):
        sx = cx + dx
        sy = cy - rim_h - int(w * 0.30)
        h = int(w * 0.22)
        draw.arc([sx - lw, sy - h, sx + lw, sy + h], start=200, end=340, fill=color, width=max(4, lw - 3))


def make_app_icons():
    size = 1024
    big = size * SS

    # ---- background：圆角渐变 ----
    bg = gradient_square(big).convert('RGBA')
    mask = Image.new('L', (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, big - 1, big - 1], radius=int(big * 0.225), fill=255)
    bg.putalpha(mask)
    bg.resize((size, size), Image.LANCZOS).save(os.path.join(MEDIA, 'background.png'))

    # ---- foreground：透明底 + 白色碗筷（系统会套圆角遮罩，所以这里不画底） ----
    fg = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)
    bowl_glyph(d, big // 2, int(big * 0.56), int(big * 0.46))
    fg.resize((size, size), Image.LANCZOS).save(os.path.join(MEDIA, 'foreground.png'))

    # ---- startIcon：带圆角的完整图标（修掉"直角橙方块"） ----
    start = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    base = gradient_square(big).convert('RGBA')
    m2 = Image.new('L', (big, big), 0)
    ImageDraw.Draw(m2).rounded_rectangle([0, 0, big - 1, big - 1], radius=int(big * 0.225), fill=255)
    base.putalpha(m2)
    start.alpha_composite(base)
    d2 = ImageDraw.Draw(start)
    bowl_glyph(d2, big // 2, int(big * 0.56), int(big * 0.46))
    start.resize((size, size), Image.LANCZOS).save(os.path.join(MEDIA, 'startIcon.png'))
    print('  ok: background / foreground / startIcon (1024²)')


def stroke_icon(name, painter, size=96, color=BRAND):
    """功能图标：透明底、描边风格，4× 超采样"""
    big = size * SS
    img = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    painter(d, big, color)
    img.resize((size, size), Image.LANCZOS).save(os.path.join(MEDIA, name))
    print('  ok: ' + name)


def paint_qa(d, S, color):
    lw = int(S * 0.075)
    # 对话气泡
    d.rounded_rectangle([S * 0.12, S * 0.14, S * 0.88, S * 0.70], radius=S * 0.18,
                        outline=color, width=lw)
    # 小尾巴
    d.polygon([(S * 0.34, S * 0.70), (S * 0.30, S * 0.86), (S * 0.50, S * 0.70)], fill=color)
    # 三个点（三问）
    for i, x in enumerate((0.30, 0.50, 0.70)):
        r = S * 0.055
        d.ellipse([S * x - r, S * 0.42 - r, S * x + r, S * 0.42 + r], fill=color)


def paint_compare(d, S, color):
    lw = int(S * 0.075)
    # 立柱 + 横梁（天平）
    d.line([(S * 0.50, S * 0.20), (S * 0.50, S * 0.66)], fill=color, width=lw)
    d.line([(S * 0.18, S * 0.30), (S * 0.82, S * 0.30)], fill=color, width=lw)
    # 底座
    d.line([(S * 0.32, S * 0.82), (S * 0.68, S * 0.82)], fill=color, width=lw)
    d.line([(S * 0.50, S * 0.66), (S * 0.50, S * 0.82)], fill=color, width=lw)
    # 两个托盘（半圆）
    for cx in (0.18, 0.82):
        d.arc([S * cx - S * 0.13, S * 0.34, S * cx + S * 0.13, S * 0.58],
              start=0, end=180, fill=color, width=lw)
        d.line([(S * cx, S * 0.30), (S * cx, S * 0.40)], fill=color, width=lw)


def paint_search(d, S, color):
    lw = int(S * 0.075)
    # 放大镜
    d.ellipse([S * 0.16, S * 0.16, S * 0.66, S * 0.66], outline=color, width=lw)
    d.line([(S * 0.60, S * 0.60), (S * 0.86, S * 0.86)], fill=color, width=lw)
    # 镜里一道勺柄/碗筷暗示（细线）
    d.line([(S * 0.30, S * 0.52), (S * 0.52, S * 0.30)], fill=color, width=max(4, lw // 2))


if __name__ == '__main__':
    os.makedirs(MEDIA, exist_ok=True)
    make_app_icons()
    stroke_icon('ic_qa.png', paint_qa)
    stroke_icon('ic_compare.png', paint_compare)
    stroke_icon('ic_search.png', paint_search)
    print('全部完成')
