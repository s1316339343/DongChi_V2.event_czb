#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""应急：把默认模型切到实测可用的 qwen-plus，并把"免费额度用尽"映射成人话。

背景（实测证据，2026-12-10）：
  qwen-flash  → 403 AllocationQuota.FreeTierOnly
                "Free quota exhausted. To continue accessing the model on a paid basis,
                 please add funds or disable the 'use free tier only' mode"
  qwen-plus   → 200 OK（583ms）
  qwen-max    → 200 OK（371ms）
即：Key 本身有付费权限，是 flash 这一条被"仅用免费额度"模式卡住。
"""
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
    print('  ok: %s : %s' % (path.split('/')[-1], name))


D = 'entry/src/main/ets/service/CloudAiService.ets'

one(D,
    """  /** 默认模型：qwen-flash 属百炼新人免费额度覆盖范围，速度快、成本低 */
  const DEFAULT_MODEL = 'qwen-flash';""",
    """  /**
   * 默认模型：qwen-plus。
   *
   * 为什么不是更便宜的 qwen-flash（2026-12-10 实测）：
   *   qwen-flash 返回 403 AllocationQuota.FreeTierOnly —— 新人免费额度用尽后，
   *   账号处于「仅使用免费额度」模式，会拒绝付费续用；
   *   而同一把 Key 调 qwen-plus / qwen-max 都返回 200。
   * 所以默认值改为实测可用的 qwen-plus；用户在设置页填 qwen-flash 仍可覆写，
   * 待控制台关闭「仅使用免费额度」或充值后即可切回。
   */
  const DEFAULT_MODEL = 'qwen-plus';""",
    '默认模型 flash→plus')

one('entry/src/main/ets/pages/AiSettings.ets',
    "TextInput({ placeholder: 'qwen-flash（留空使用默认）', text: this.modelInput })",
    "TextInput({ placeholder: 'qwen-plus（留空使用默认）', text: this.modelInput })",
    '设置页占位符')

one('entry/src/main/ets/pages/AiSettings.ets',
    "Text('推荐 qwen-flash：速度快、在免费额度覆盖范围内。也可填 qwen-plus 等更强的模型。')",
    "Text('推荐 qwen-plus：实测可用、速度与质量平衡。qwen-flash 更便宜，但需在百炼控制台关闭「仅使用免费额度」或充值后才能调用。')",
    '设置页推荐说明')

# friendlyError：把配额类错误单独映射，并给出可执行的下一步
one(D,
    """      if (msg.indexOf('403') >= 0) {
        return '无权访问该模型：可能是免费额度已用尽，或该模型未开通';
      }""",
    """      // 配额类错误要先于泛化的 403 判断，否则用户只会看到"无权访问"，不知道要做什么
      if (msg.indexOf('FreeTierOnly') >= 0 || msg.indexOf('Free quota exhausted') >= 0) {
        return '该模型的免费额度已用尽：请在百炼控制台关闭「仅使用免费额度」或充值后重试，' +
          '也可在设置里改用 qwen-plus';
      }
      if (msg.indexOf('AllocationQuota') >= 0) {
        return '模型额度不足：请检查百炼控制台的额度与「仅使用免费额度」开关';
      }
      if (msg.indexOf('Arrearage') >= 0 || msg.indexOf('欠费') >= 0) {
        return '账户欠费：请在百炼控制台充值后重试';
      }
      if (msg.indexOf('403') >= 0) {
        return '无权访问该模型：可能是免费额度已用尽，或该模型未开通';
      }""",
    'friendlyError 配额映射')

print('共 %d 处' % n)
