// tools/replay/replay.mjs
//
// 【这是干什么的】
// 不需要网络、不需要 API Key、不需要鸿蒙设备，把夹具里那次真实运行**确定性重演**一遍：
//   1) 用当前代码重新检索候选（证明检索层可复现）
//   2) 用夹具里记录的模型原始输出，重新过闸门（证明校验层可复现）
//   3) 与夹具里记录的最终结果逐项比对（不一致就报错，不静默放过）
//   4) 生成一份离线 HTML 报告，双击即可看完整链路
//
// 【用法】
//   node tools/replay/replay.mjs              # 回放全部夹具并生成报告
//   node tools/replay/replay.mjs --check      # 只校验（供 scripts/verify.mjs 调用），无输出成功
//
// 【诚实边界】
// 报告页会写明：这是**回放**，不是实时调用；证明的是"给定该次模型输出，链路可确定性重演"，
// 不代表"模型每次都这么答"。

import fs from 'node:fs';
import path from 'node:path';
import {
  loadDishes, loadScenarios, scoreDishes, buildCandidates,
  extractJsonObject, validateRerank, buildRerankPrompt, buildSystemPrompt
} from '../eval/lib/kitchen.mjs';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const DATA_DIR = path.join(HERE, 'data');
const CHECK_ONLY = process.argv.includes('--check');
const REPORT = path.join(HERE, 'replay-report.html');

function log(s) {
  if (!CHECK_ONLY) console.log(s);
}

function esc(s) {
  return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

if (!fs.existsSync(DATA_DIR)) {
  console.error('缺少夹具目录 tools/replay/data/（先跑 capture.mjs）');
  process.exit(1);
}
const files = fs.readdirSync(DATA_DIR).filter(f => f.endsWith('.json')).sort();
if (files.length === 0) {
  console.error('夹具目录为空（先跑 capture.mjs）');
  process.exit(1);
}

const dishes = loadDishes();
const scenarios = loadScenarios();
const runs = [];
let failures = 0;

for (const f of files) {
  const fx = JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf8'));
  const sc = scenarios.find(s => s.id === fx.scenarioId);
  const problems = [];

  // ---- 步骤 1：检索层重算 ----
  const scored = scoreDishes(dishes, fx.conditions, fx.priority || 'balanced');
  const candidates = buildCandidates(scored, fx.conditions);
  const candidateNames = candidates.map(c => c.name);
  const samePool = candidateNames.length === fx.retrieval.candidateNames.length &&
    candidateNames.every((n, i) => n === fx.retrieval.candidateNames[i]);
  if (!samePool) problems.push('检索层不可复现：候选与夹具不同');

  // ---- 步骤 2：提示词重算 ----
  const sys = buildSystemPrompt();
  const usr = buildRerankPrompt(fx.conditions, candidates, fx.userNote || '');
  const samePrompt = sys === fx.prompts.system && usr === fx.prompts.user;
  if (!samePrompt) problems.push('提示词与夹具不同（提示词改过但没重新抓夹具）');

  // ---- 步骤 3：用夹具里的模型原始输出重过闸门 ----
  const jsonText = extractJsonObject(fx.modelRaw);
  let gated = { items: [], dropped: { hallucination: 0, dietBlocked: 0, dup: 0 }, logs: [] };
  if (jsonText === '') {
    problems.push('夹具里的模型输出不是合法 JSON');
  } else {
    gated = validateRerank(JSON.parse(jsonText), candidateNames, fx.conditions);
  }
  const got = gated.items.map(i => i.name);
  const want = fx.gates.accepted.map(i => i.name);
  const sameResult = got.length === want.length && got.every((n, i) => n === want[i]);
  if (!sameResult) problems.push('闸门结论与夹具不同：' + JSON.stringify(got) + ' vs ' + JSON.stringify(want));

  if (problems.length > 0) {
    failures++;
    log('✗ ' + fx.scenarioId + '  ' + problems.join('；'));
  } else {
    log('✓ ' + fx.scenarioId + '  检索 ' + candidateNames.length + ' 道 → 闸门接受 ' +
      got.length + ' 道 → 与夹具一致');
  }

  runs.push({ fx, sc, candidateNames, gated, problems, samePool, samePrompt, sameResult });
}

if (CHECK_ONLY) {
  process.exit(failures === 0 ? 0 : 1);
}

// ---------------- 生成离线报告 ----------------
const total = runs.length;
const okCount = total - failures;
const rows = runs.map(({ fx, sc, candidateNames, gated, problems }) => {
  const accepted = gated.items.map((it, i) =>
    '<tr><td>' + (i + 1) + '</td><td>' + esc(it.name) + '</td><td>' + esc(it.reason || '') + '</td></tr>'
  ).join('');
  const candList = candidateNames.map((n, i) => '<li>' + (i + 1) + '. ' + esc(n) + '</li>').join('');
  const status = problems.length === 0
    ? '<span class="ok">✓ 与夹具一致</span>'
    : '<span class="bad">✗ ' + esc(problems.join('；')) + '</span>';
  return `
<section>
  <h2>${esc(fx.scenarioId)}　${esc(fx.scenarioTitle || (sc ? sc.title : ''))}</h2>
  <p class="meta">抓取时间 ${esc(fx.capturedAt)}　模型 <code>${esc(fx.model)}</code>　
     temperature ${esc(fx.temperature)}　tokens ${esc(fx.modelTokens)}　延迟 ${esc(fx.modelLatencyMs)}ms</p>
  <p>${status}</p>

  <h3>① 本地检索（确定性）</h3>
  <p>499 道菜 → 硬约束过滤 → 打分 → 取候选 <b>${candidateNames.length}</b> 道：</p>
  <ol class="cand">${candList}</ol>

  <h3>② 模型原始输出（夹具内的真实响应，不重新调用）</h3>
  <pre>${esc(fx.modelRaw)}</pre>

  <h3>③ 闸门判定</h3>
  <p>丢弃：幻觉 ${gated.dropped.hallucination}　忌口 ${gated.dropped.dietBlocked}　重复 ${gated.dropped.dup}</p>
  <table cellspacing="0" cellpadding="6">
    <tr><th>#</th><th>菜名</th><th>理由（模型写的，未经改写）</th></tr>
    ${accepted}
  </table>

  <h3>④ 与纯规则的差异</h3>
  <p>规则臂（不调模型）给出：${fx.ruleArm.map(r => esc(r.name)).join('、') || '（空）'}</p>
</section>`;
}).join('\n');

const html = `<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<title>懂吃 · 零依赖复现报告</title>
<style>
 body{font-family:-apple-system,"Segoe UI","Microsoft YaHei",sans-serif;max-width:920px;margin:0 auto;padding:32px 20px;color:#1a1a1a;background:#fafafa;line-height:1.65}
 h1{font-size:26px;margin:0 0 6px} .sub{color:#666;margin:0 0 20px}
 .banner{background:#FFF4EC;border-left:4px solid #FF6B35;padding:12px 16px;border-radius:6px;margin:0 0 24px}
 .banner b{color:#C2410C}
 section{background:#fff;border:1px solid #eee;border-radius:12px;padding:20px 22px;margin:0 0 18px}
 h2{font-size:19px;margin:0 0 6px} h3{font-size:14px;margin:18px 0 8px;color:#333}
 .meta{color:#777;font-size:12px;margin:0}
 pre{background:#f6f6f6;padding:12px;border-radius:8px;overflow:auto;font-size:12px;white-space:pre-wrap}
 table{border-collapse:collapse;width:100%;font-size:13px} th{background:#f6f6f6;text-align:left;border-bottom:1px solid #eee}
 td{border-bottom:1px solid #f2f2f2}
 .cand{font-size:13px;columns:2;margin:6px 0 0 18px}
 .ok{color:#2E7D32;font-weight:600} .bad{color:#C62828;font-weight:600}
 code{background:#f2f2f2;padding:1px 4px;border-radius:3px;font-size:12px}
 .foot{color:#777;font-size:12px;margin-top:24px}
</style></head>
<body>
<h1>懂吃 · 零依赖复现报告</h1>
<p class="sub">回放 ${total} 次真实运行　·　一致 <b class="ok">${okCount}</b> / ${total}</p>

<div class="banner">
  <b>这是回放，不是实时调用。</b><br>
  本页不需要网络、不需要 API Key、不需要鸿蒙设备。数据来自一次真实模型调用（时间与模型见每节标注），
  回放时：检索层用当前代码重新计算并与夹具逐项比对，模型输出直接取夹具原始文本重新过闸门，
  最终结果与夹具不一致会直接标红。<br>
  <b>它证明的是</b>「给定这次模型输出，检索→闸门→理由这条链路可以确定性重演」；<br>
  <b>它不证明</b>「模型每次都会这么答」——生成有随机性，这也是为什么只做回放、不改写成"实时"。
</div>

${rows}

<p class="foot">
  重新抓取：<code>node tools/replay/capture.mjs --scenario S07</code>　·　
  回放校验：<code>node tools/replay/replay.mjs</code>（<code>--check</code> 供自检调用）<br>
  夹具目录：<code>tools/replay/data/</code>
</p>
</body></html>
`;

fs.writeFileSync(REPORT, html, 'utf8');
console.log('');
console.log('报告已生成：' + path.relative(process.cwd(), REPORT));
console.log('一致 ' + okCount + ' / ' + total + (failures > 0 ? '（有 ' + failures + ' 个不一致）' : ''));
process.exit(failures === 0 ? 0 : 1);
