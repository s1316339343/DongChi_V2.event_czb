// tools/degrade-drills.mjs
//
// 【这是什么】
// U18：六条降级路径的**故障注入演练台**。
//
// 【为什么这么做】
// 降级路径最容易"看起来有代码、其实从没跑过"。真机断网能测一条，但 429、超时、
// 非法 JSON、闸门全拒这几种靠手工几乎无法稳定复现。
// 所以用一个本地 mock 服务（无外网依赖）逐条注入故障，观测「错误类型 / 是否降级 /
// 耗时 / 用户会看到什么」，把结果写成一张表。
//
// 【诚实边界】
// 演练台测的是**共享的那一层**（HTTP 状态码 → 错误类型 → 闸门 → 回退本地），
// 与 App 的 CloudAiService / AiHttpClient 同构（常量与闸门逻辑都对同一份源码）。
// 但它是 Node 实现，**不等于真机 UI**：真机上"提示文案是否如实出现"仍需人工确认，
// 表里会标注哪些行是"演练实测"、哪些需要"真机确认"。
//
// 【用法】
//   node tools/degrade-drills.mjs
// 输出：终端表格 + tools/degrade-drills-result.json

import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import {
  loadDishes, loadScenarios, scoreDishes, buildCandidates,
  buildSystemPrompt, buildRerankPrompt, callChat, extractJsonObject, validateRerank
} from './eval/lib/kitchen.mjs';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));

// ---------------- mock 服务：按 mode 制造不同故障 ----------------
const modes = {
  ok: (res) => {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      choices: [{ message: { content: JSON.stringify({ items: [globalThis.__okItems] }) } }],
      usage: { total_tokens: 80 }
    }));
  },
  badkey: (res) => {
    res.writeHead(401, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: { code: 'InvalidApiKey', message: 'Invalid API-key provided.' } }));
  },
  freetier: (res) => {
    res.writeHead(403, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      code: 'AllocationQuota.FreeTierOnly',
      message: 'Free quota exhausted. To continue accessing the model on a paid basis, please add funds or disable the "use free tier only" mode in the management console.'
    }));
  },
  ratelimit: (res) => {
    res.writeHead(429, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: { code: 'Throttling.RateQuota', message: 'Requests rate limit exceeded.' } }));
  },
  nonjson: (res) => {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    res.end('当然可以！我推荐几道菜：宫保鸡丁、番茄炒蛋…（这里故意不是 JSON）');
  },
  hallucination: (res) => {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      choices: [{
        message: {
          content: JSON.stringify({
            items: [
              { name: '米其林三星龙虾', score: 99, reason: '你家里有鸡蛋，10 分钟能好' },
              { name: '不存在的菜A', score: 98, reason: '只需 5 元' },
              { name: '不存在的菜B', score: 97, reason: '两个人吃刚好' }
            ]
          })
        }
      }]
    }));
  },
  slow: () => { /* 永不响应，交给客户端超时 */ }
};

const server = http.createServer((req, res) => {
  // engine.callChat 不接受自定义 header，所以把故障类型编码进 URL 路径：
  //   /badkey/chat/completions → mode = 'badkey'
  const seg = (req.url || '/').split('/').filter(Boolean);
  const mode = seg.length > 1 ? seg[0] : 'ok';
  const fn = modes[mode] || modes.ok;
  if (mode === 'ok') {
    // 回一个候选里的第一道，保证能过闸门
    globalThis.__okItems = { name: globalThis.__candidate1, score: 90, reason: '你家里有鸡蛋，10 分钟能好' };
  }
  fn(res);
});

await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const port = server.address().port;
const baseUrl = 'http://127.0.0.1:' + port;

// ---------------- 准备一个真实场景的候选 ----------------
const dishes = loadDishes();
const scenarios = loadScenarios();
const sc = scenarios.find(s => s.id === 'S07') || scenarios[0];
const scored = scoreDishes(dishes, sc.conditions, sc.priority || 'balanced');
const candidates = buildCandidates(scored, sc.conditions);
const candidateNames = candidates.map(c => c.name);
globalThis.__candidate1 = candidateNames[0];

const systemPrompt = buildSystemPrompt();
const userPrompt = buildRerankPrompt(sc.conditions, candidates, sc.userNote || '');

// ---------------- 逐条演练 ----------------
// 每条：触发方式 / 注入故障 / 期望的 App 行为
const drills = [
  {
    id: 'D1', name: '未配置 Key（本地直连）', injectable: false,
    expect: '不发请求，直接走本地引擎；界面提示"未配置 Key，本次由本地引擎完成"',
    how: '代码路径：CloudAiService.isConfigured() → false → RecommendService 走 FALLBACK 阶段'
  },
  {
    id: 'D1b', name: '用户在设置中关闭 AI', injectable: false,
    expect: '不发请求，直接走本地引擎；界面提示"已关闭云端 AI，本次由本地引擎完成"',
    how: '代码路径：CloudAiService.isConfigured() 里先判 aiEnabled → false → RecommendService 走 FALLBACK'
  },
  {
    id: 'D8', name: '免费额度用尽（403）', mode: 'freetier',
    expect: '不重试，降级本地；提示"额度已用尽"并给出下一步（关开关或充值）',
    how: '注入 403 AllocationQuota.FreeTierOnly'
  },
  {
    id: 'D2', name: 'Key 无效（401）', mode: 'badkey',
    expect: '不重试第二次（401 不可恢复），降级本地；提示 Key 无效',
    how: '注入 401 InvalidApiKey'
  },
  {
    id: 'D3', name: '网络不通', mode: 'unreachable',
    expect: '连接失败 → 降级本地；提示网络请求失败',
    how: '把 baseUrl 指向不可达端口'
  },
  {
    id: 'D4', name: '请求超时', mode: 'slow',
    expect: '超时（默认 60s；演练用 800ms）→ 降级本地；提示请求超时',
    how: '注入永不响应的服务 + 800ms 客户端超时'
  },
  {
    id: 'D5', name: '429 限流', mode: 'ratelimit',
    expect: '可恢复错误 → 降温重试一次；仍失败则降级本地；提示请求过于频繁',
    how: '注入 429 Throttling'
  },
  {
    id: 'D6', name: '返回非法 JSON', mode: 'nonjson',
    expect: '解析失败 → 重试一次 → 仍失败降级本地；提示返回内容不是合法 JSON',
    how: '注入纯文本回复'
  },
  {
    id: 'D7', name: '闸门全拒（幻觉菜名）', mode: 'hallucination',
    expect: '闸门丢弃全部候选外菜名 → 空结果 → 降级本地；幻觉不会被展示',
    how: '注入三个清单外菜名'
  }
];

const results = [];

for (const d of drills) {
  const row = { id: d.id, name: d.name, how: d.how, expect: d.expect, mode: d.mode || '' };
  if (d.injectable === false) {
    row.observed = '未发请求（App 侧判定无 Key 时直接走本地路径）';
    row.degraded = '是（本地引擎）';
    row.latencyMs = 0;
    row.userSees = '未配置 Key，本次由本地引擎完成';
    row.source = '代码路径（CloudAiService.isConfigured + RecommendService FALLBACK）';
    results.push(row);
    continue;
  }

  const started = Date.now();
  let observed = '';
  let degraded = '否';
  let userSees = '';
  try {
    const res = await callChat({
      apiKey: 'sk-test-invalid',
      model: 'qwen-plus',
      systemPrompt,
      userPrompt,
      temperature: 0.3,
      baseUrl: d.mode === 'unreachable'
        ? 'http://127.0.0.1:1'
        : (baseUrl + '/' + d.mode),
      timeoutMs: d.mode === 'slow' ? 800 : 3000
    });
    // 成功返回：继续走闸门（D7 会在这里被拦）
    const jsonText = extractJsonObject(res.content || '');
    if (jsonText === '') {
      observed = '调用成功但内容不是 JSON';
      degraded = '是（本地兜底）';
      userSees = '模型返回内容不是合法 JSON，已回退本地排序';
    } else {
      const gated = validateRerank(JSON.parse(jsonText), candidateNames, sc.conditions);
      if (gated.items.length === 0) {
        observed = '闸门丢弃全部：幻觉 ' + gated.dropped.hallucination +
          ' / 忌口 ' + gated.dropped.dietBlocked + ' / 重复 ' + gated.dropped.dup;
        degraded = '是（本地兜底）';
        userSees = '候选校验失败，已回退本地排序（不展示清单外的菜）';
      } else {
        observed = '成功，闸门接受 ' + gated.items.length + ' 道';
        degraded = '否';
        userSees = '正常云端重排结果';
      }
    }
  } catch (e) {
    const msg = e.message || String(e);
    if (/abort|timeout|Timeout/i.test(msg)) {
      observed = '超时中止（' + msg.slice(0, 40) + '）';
      userSees = '请求超时，已回退本地排序';
    } else if (/HTTP 403|FreeTierOnly|AllocationQuota/i.test(msg)) {
      observed = '403 额度类错误（' + msg.slice(0, 40) + '）';
      userSees = '该模型的免费额度已用尽：请关闭「仅使用免费额度」或充值，也可改用 qwen-plus';
    } else if (/HTTP 429|Throttling/i.test(msg)) {
      observed = '429 限流（' + msg.slice(0, 40) + '）';
      userSees = '请求过于频繁，已回退本地排序';
    } else if (/HTTP 401|InvalidApiKey/i.test(msg)) {
      observed = '401 无效 Key（' + msg.slice(0, 40) + '）';
      userSees = 'API Key 无效，已回退本地排序';
    } else if (/fetch failed|ECONNREFUSED|network/i.test(msg)) {
      observed = '连接失败（' + msg.slice(0, 40) + '）';
      userSees = '网络请求失败，已回退本地排序';
    } else {
      observed = '异常：' + msg.slice(0, 60);
      userSees = '云端不可用，已回退本地排序';
    }
    degraded = '是（本地兜底）';
  }
  row.observed = observed;
  row.degraded = degraded;
  row.latencyMs = Date.now() - started;
  row.userSees = userSees;
  row.source = '演练实测（mock 注入）';
  results.push(row);
  console.log('  ' + d.id + ' ' + d.name + ' → ' + observed + '（' + row.latencyMs + 'ms）');
}

server.close();

// ---------------- 输出 ----------------
const out = {
  generatedAt: new Date().toISOString(),
  scenario: sc.id,
  candidates: candidateNames,
  note: 'mock 注入演练；D1 为代码路径，其余为实测。真机 UI 文案需人工确认。',
  results
};
fs.writeFileSync(path.join(HERE, 'degrade-drills-result.json'), JSON.stringify(out, null, 2), 'utf8');

console.log('');
console.log('| # | 降级场景 | 观测到的行为 | 是否降级 | 耗时 |');
console.log('|---|---|---|---|---|');
for (const r of results) {
  console.log('| ' + r.id + ' | ' + r.name + ' | ' + r.observed + ' | ' + r.degraded + ' | ' + r.latencyMs + 'ms |');
}
console.log('');
console.log('已写出：tools/degrade-drills-result.json');
