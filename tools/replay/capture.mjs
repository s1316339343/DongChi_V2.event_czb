// tools/replay/capture.mjs
//
// 【这是干什么的】
// 抓一次「真实模型响应」，连同当时的候选、提示词、闸门判定一起存成夹具（fixture）。
// 之后任何人（评委 / 换台电脑 / 断网 / 没有 API Key）都能用 replay.mjs 把整条链路重放一遍。
//
// 【为什么需要它】
// 原先"可复现"要求：一台鸿蒙设备 + 一个百炼账号 + 有效额度。
// 评委做不到，于是"可复现"这条只能靠信任。夹具把这件事变成"双击就能看"。
//
// 【用法】
//   node tools/replay/capture.mjs --scenario S07 [--model qwen-plus]
// 需要 DASHSCOPE_API_KEY（仅抓取时需要，回放时不需要）。
//
// 【诚实边界】
// 夹具里明确记录 model / temperature / 抓取时间，报告页也标注"回放数据，非实时调用"。
// 回放证明的是"给定这次模型输出，整条链路（检索→闸门→理由）能确定性重演"，
// 不等于"模型每次都会这么答"——这一点写进报告，不靠读者自己领会。

import fs from 'node:fs';
import path from 'node:path';
import { execSync } from 'node:child_process';
import {
  loadDishes, loadScenarios, scoreDishes, buildCandidates, localPicks,
  buildSystemPrompt, buildRerankPrompt, callChat, validateRerank, extractJsonObject,
  RESULT_COUNT
} from '../eval/lib/kitchen.mjs';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const DATA_DIR = path.join(HERE, 'data');

function arg(name, fallback) {
  const i = process.argv.indexOf('--' + name);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

function readKey() {
  if (process.env.DASHSCOPE_API_KEY) return process.env.DASHSCOPE_API_KEY.trim();
  try {
    const out = execSync(
      'powershell -NoProfile -Command "[Environment]::GetEnvironmentVariable(\'DASHSCOPE_API_KEY\',\'User\')"',
      { encoding: 'utf8' }
    );
    return (out || '').trim();
  } catch (_) {
    return '';
  }
}

const scenarioId = arg('scenario', 'S07');
const model = arg('model', 'qwen-plus');
const key = readKey();
if (!key) {
  console.error('缺少 DASHSCOPE_API_KEY（抓取需要，回放不需要）');
  process.exit(1);
}

const dishes = loadDishes();
const scenarios = loadScenarios();
const sc = scenarios.find(s => s.id === scenarioId);
if (!sc) {
  console.error('未找到场景：' + scenarioId);
  process.exit(1);
}

const conditions = sc.conditions;
const priority = sc.priority || 'balanced';
const userNote = sc.userNote || '';

console.log('场景 ' + sc.id + '：' + sc.title);
const scored = scoreDishes(dishes, conditions, priority);
const candidates = buildCandidates(scored, conditions);
const candidateNames = candidates.map(c => c.name);
console.log('候选 ' + candidateNames.length + ' 道：' + candidateNames.join('、'));

const systemPrompt = buildSystemPrompt();
const userPrompt = buildRerankPrompt(conditions, candidates, userNote);

console.log('调用模型（' + model + '，temperature=0.3）…');
const res = await callChat({
  apiKey: key, model, systemPrompt, userPrompt, temperature: 0.3
});
const raw = res.content || '';
console.log('返回 ' + raw.length + ' 字，' + (res.tokens || 0) + ' tokens，' + (res.latencyMs || 0) + 'ms');

const jsonText = extractJsonObject(raw);
if (jsonText === '') {
  console.error('模型这次没返回合法 JSON，换个场景或重跑');
  process.exit(1);
}
const payload = JSON.parse(jsonText);
const { items, dropped, logs } = validateRerank(payload, candidateNames, conditions);

const ruleItems = localPicks(scored, conditions).map(i => ({ name: i.name, reason: i.reason || '' }));

const fixture = {
  schemaVersion: 1,
  scenarioId: sc.id,
  scenarioTitle: sc.title,
  capturedAt: new Date().toISOString(),
  model,
  temperature: 0.3,
  conditions,
  priority,
  userNote,
  prompts: { system: systemPrompt, user: userPrompt },
  retrieval: {
    dishCount: dishes.length,
    candidateNames
  },
  modelRaw: raw,
  modelTokens: res.tokens || 0,
  modelLatencyMs: res.latencyMs || 0,
  gates: {
    dropped,
    logs,
    accepted: items.map(i => ({ name: i.name, reason: i.reason || '' }))
  },
  ruleArm: ruleItems,
  resultCount: RESULT_COUNT
};

fs.mkdirSync(DATA_DIR, { recursive: true });
const outFile = path.join(DATA_DIR, sc.id + '.json');
fs.writeFileSync(outFile, JSON.stringify(fixture, null, 2) + '\n', 'utf8');
console.log('已写入夹具：' + path.relative(process.cwd(), outFile));
console.log('闸门：接受 ' + items.length + '，丢弃 幻觉 ' + dropped.hallucination +
  ' / 忌口 ' + dropped.dietBlocked + ' / 重复 ' + dropped.dup);
