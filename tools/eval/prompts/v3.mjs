// tools/eval/prompts/v3.mjs
//
// 【这是什么】
// 提示词 A/B 里的 v3：**精简版**。
//
// 【为什么做精简版】
// v2 的实验结果（60 场景配对）是全线「无显著差异」，但 tokens +30%、延迟 +28%、解析率 100%→98%。
// 也就是说：在 v1 已经把关键指标（理由引用 0.983、形态 2.62、幻觉 0）做到很高之后，
// **再增加提示词信息量的边际收益为零，成本却实打实上升。**
//
// 所以 v3 换方向：删掉 v1 里"模型自己也能做到"的冗余说明，只保留不可放弃的约束，
// 目标是「指标非劣 + token 明显更少」。
//
// 【删了什么，为什么可以删】
// - 规则 2 的例子式描述（"几人吃、冰箱里已有什么…"）→ 模型看到条件块自然知道；理由质量由闸门与判据度量，不靠叮嘱。
// - 规则 6 的长段解释 → 压成一句锚点。
// - "禁止 markdown/解释文字"与输出格式合并为一行（闸门本来就会拦）。
// - 形态规则保留（这是唯一实测有波动、且靠提示词可能改善的点），但只留一句。

export function buildSystemPromptV3() {
  return '你是「懂吃」App 的美食顾问，只在给定候选清单内排序并写理由。\n' +
    '约束：① 只从候选清单选，禁止编造菜名；② 恰好 3 道，做法尽量不同（汤/蒸/炒/炖/主食…）；' +
    '③ 理由 ≤30 字，必须落到具体事实（食材名、分钟数、元数、人数之一），不写空话；' +
    '④ 候选已按本地得分降序，除非用户处境有明确相反信号，前 3 名从前 6 道里出。\n' +
    '只输出 JSON：{"items":[{"name":"菜名","score":92,"reason":"理由"}]}（score 为 0-100 整数）。';
}

export function buildRerankPromptV3(conditions, candidates, userNote, buildConditionsBlock, RESULT_COUNT) {
  const lines = buildConditionsBlock(conditions, userNote);
  lines.push('');
  lines.push('【候选】（只能从这里选，' + candidates.length + ' 道，按本地得分降序）');
  candidates.forEach((c, i) => {
    let line = (i + 1).toString() + '. ' + c.name + '｜' + c.category +
      '｜自己做 ' + c.cookTime + '/' + c.cookCost + '元' +
      '｜外卖 ' + c.deliveryTime + '/' + c.deliveryCost + '元';
    if (c.requiredIngredients.length > 0) {
      line += '｜需要：' + c.requiredIngredients.join('、') +
        '（已有 ' + c.ownedCount + '/' + c.requiredIngredients.length + '）';
    }
    lines.push(line);
  });
  lines.push('');
  lines.push('输出 ' + RESULT_COUNT + ' 道，做法不同，理由含具体事实，JSON 输出。');
  return lines.join('\n');
}
