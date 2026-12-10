#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""S13 第 1 步（重写：避免 ASCII 引号冲突）：形态判定从「后缀」改为「有序规则」。"""
import io
import re
import sys

sys.stdout.reconfigure(encoding='utf-8')

RULES = [
    '主食:饭,面,粉,粥,饼,饺,包,馒头,花卷,馍,馄饨,烧麦,米线,河粉',
    '汤羹:汤,羹',
    '凉菜:沙拉,凉拌',
    '蒸:蒸',
    '炒:炒,爆,溜,熘,煸',
    '炖煮:炖,焖,煲,煮,汆,涮,煨,干锅,砂锅,回锅',
    '煎烤:煎,炸,烤,铁板,手抓',
    '烧卤:红烧,卤,酱,烧,烩,白灼',
    '甜品:奶昔,酸奶,奶碗,布丁,甜,杯',
]
arr = ', '.join("'%s'" % r for r in RULES)
n = 0

# ---------------- 1) 评测侧 ----------------
P1 = 'tools/eval/lib/engine.mjs'
t = io.open(P1, encoding='utf-8').read()
old1 = """const FORM_SUFFIXES = ['沙拉', '汤', '粥', '面', '饭', '饼', '饺', '包', '粉', '锅', '卷', '串'];
export const FORM_QUOTA = 2;

export function formOf(name) {
  for (const suffix of FORM_SUFFIXES) {
    if (name.endsWith(suffix)) return suffix;
  }
  return '其他';
}"""
new1 = (
    '// 形态规则：有序匹配，格式「形态:标记1,标记2,...」。\n'
    '// 顺序即优先级：先主食（蛋炒饭算主食，不算炒），再按烹饪方式，最后按品类。\n'
    '// 这份字面量必须与 entry/src/main/ets/service/RecommendService.ets 的 FORM_RULES 逐字一致；\n'
    '// node scripts/verify.mjs 会直接比对两边，不一致就红。\n'
    'export const FORM_RULES = [%s];\n'
    'export const FORM_QUOTA = 2;\n'
    "export const FORM_FALLBACK = '家常';\n"
    '\n'
    'export function formOf(name) {\n'
    '  for (const rule of FORM_RULES) {\n'
    "    const sep = rule.indexOf(':');\n"
    '    const label = rule.slice(0, sep);\n'
    "    const marks = rule.slice(sep + 1).split(',');\n"
    '    for (const m of marks) {\n'
    '      if (name.indexOf(m) >= 0) return label;\n'
    '    }\n'
    '  }\n'
    '  return FORM_FALLBACK;\n'
    '}'
) % arr
if old1 not in t:
    raise SystemExit('未命中 eval formOf')
io.open(P1, 'w', encoding='utf-8', newline='\n').write(t.replace(old1, new1, 1))
n += 1
print('  eval engine.mjs : formOf 改为规则匹配')

# ---------------- 2) 应用侧 ----------------
P2 = 'entry/src/main/ets/service/RecommendService.ets'
a = io.open(P2, encoding='utf-8').read()

m2 = re.search(
    r"    /\*\*\n     \* 菜品形态后缀（用于候选窗口的同形态配额）。\n[\s\S]*?"
    r"private static readonly FORM_SUFFIXES: string\[\] = \[[^\]]*\];\n", a)
if not m2:
    raise SystemExit('未命中应用侧 FORM_SUFFIXES')
new2 = (
    '    /**\n'
    '     * 菜品形态规则：有序匹配，格式「形态:标记1,标记2,...」。\n'
    '     * 顺序即优先级：先主食（蛋炒饭算主食，不算炒），再按烹饪方式，最后按品类。\n'
    '     * 必须与 tools/eval/lib/engine.mjs 的 FORM_RULES 逐字一致（verify 会直接比对）。\n'
    '     *\n'
    '     * 为什么从后缀改成规则：旧后缀表只覆盖 12 个结尾，499 道菜里 58.5% 落进兜底类，\n'
    '     * 于是「鸡蛋羹 / 虾仁蒸蛋 / 肉末蒸蛋」被判成三种不同形态（S7 的 S42 场景暴露）。\n'
    '     */\n'
    '    private static readonly FORM_RULES: string[] = [%s];\n' % arr
)
a = a[:m2.start()] + new2 + a[m2.end():]

m3 = re.search(
    r"    /\*\*\n     \* 菜品形态：按菜名结尾判定[\s\S]*?"
    r"private static formOf\(name: string\): string \{\n[\s\S]*?\n    \}\n", a)
if not m3:
    raise SystemExit('未命中应用侧 formOf')
new3 = (
    '    /**\n'
    '     * 菜品形态：按有序规则匹配（先主食，再烹饪方式，最后品类），兜底为「家常」。\n'
    '     * 与 tools/eval/lib/engine.mjs 的 formOf 逐字对应。\n'
    '     */\n'
    '    private static formOf(name: string): string {\n'
    '      for (const rule of RecommendService.FORM_RULES) {\n'
    "        const sep: number = rule.indexOf(':');\n"
    '        const label: string = rule.substring(0, sep);\n'
    "        const marks: string[] = rule.substring(sep + 1).split(',');\n"
    '        for (const m of marks) {\n'
    '          if (name.indexOf(m) >= 0) {\n'
    '            return label;\n'
    '          }\n'
    '        }\n'
    '      }\n'
    "      return '家常';\n"
    '    }\n'
)
a = a[:m3.start()] + new3 + a[m3.end():]

old4 = "        if (form !== '其他' && used >= RecommendService.FORM_QUOTA) {"
new4 = (
    '        // S13：不再豁免兜底类。原来「其他」不受配额约束，等于允许三道同类占满窗口。\n'
    '        if (used >= RecommendService.FORM_QUOTA) {'
)
if old4 not in a:
    raise SystemExit('未命中配额判断行')
a = a.replace(old4, new4, 1)

io.open(P2, 'w', encoding='utf-8', newline='\n').write(a)
n += 1
print('  应用侧 RecommendService : FORM_RULES + formOf + 配额统一')

print('共 %d 处' % n)
