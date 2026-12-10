#!/usr/bin/env node
/**
 * update-history.mjs — 从真实 git log 重新生成 HISTORY.md 的国赛段逐笔表
 *
 * 为什么需要它
 * -----------
 * HISTORY 里那张表原来是**手抄**的 29 行。后来提交涨到 60 条，表格没人更新，
 * 于是文档写 29、仓库有 60 —— 这种错最伤，因为它恰好出现在"我们很重视可追溯"这份文件里。
 * 凡是能现算的数字都不该手写。
 *
 * 做法
 * ----
 * 1. 取 `git log dcf327f..HEAD`（起止点与文档一致）；
 * 2. 按提交信息与日期把每条映射到"对应轮次"（规则集中在 roundOf 里，便于核对）；
 * 3. 只替换 `### 3.2` 与 `### 3.3` 之间的表格段落，其余内容不动；
 * 4. 顺带把顶部汇总表与第三章标题里的提交数改成真实值。
 *
 * 用法：
 *   node tools/update-history.mjs           # 重写 HISTORY.md
 *   node tools/update-history.mjs --check   # 只检查是否过期，不改文件（供 CI 用）
 */
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';

const BASE = 'dcf327f';
const FILE = 'HISTORY.md';
const CHECK_ONLY = process.argv.includes('--check');

function git(args) {
  return execFileSync('git', args, { encoding: 'utf8' });
}

const raw = git(['log', '--format=%h|%cd|%s', '--date=format:%m-%d %H:%M', `${BASE}..HEAD`]).trim();
const rows = raw.split('\n').filter(Boolean).map((l) => {
  const [h, d, s] = l.split('|');
  return { h, d, s };
}).reverse(); // 从旧到新

/** 提交 → 轮次/清单项。规则写在这里，便于人工核对是否合理。 */
function roundOf(date, subject) {
  const day = date.split(' ')[0];
  if (day <= '12-05') {
    // 12-05 及以前的国赛提交属于 Prompt 链 05–09（范围见 3.3）
    if (/readme|README/.test(subject)) return '08 复现台';
    if (/eval|评测|compare/.test(subject)) return '06 评测';
    if (/tie-break|提示词|统计/.test(subject)) return '07 修复';
    if (/release|demo|Gitee|复现/.test(subject)) return '08 复现台';
    if (/文档|PDF|第九章/.test(subject)) return '09 文档';
    return '05–09 链';
  }
  // 12-06 之后：本轮冲刺，按提交信息里的清单项前缀
  const tags = [
    ['S1–S4', 'S1–S4 数据'], ['P1-b', 'S1 复修'], ['S3', 'S3 问卷'], ['S2', 'S2 任务测试'],
    ['S5', 'S5 工具循环'], ['S6', 'S6 偏好画像'], ['S7', 'S7 场景扩容'], ['S8', 'S8 工程收口'],
    ['S9', 'S9 入口页'], ['S10', 'S10 标记机制'],
    ['A10', 'A10 评测图'], ['E8', 'E8 告警'], ['E5', 'E5/E6 收口'], ['D5', 'D5–D7 数据来源'],
    ['C9', 'C9 对抗用例'], ['C5', 'C5–C7 工具层'], ['F-A', 'F-A 卡点'],
    ['F1', 'F1/F6 可解释'], ['F2', 'F2–F4 体感'],
  ];
  for (const [tag, label] of tags) {
    if (subject.includes(tag)) return label;
  }
  return '本轮冲刺';
}

const table = ['| # | 提交 | 时间 | 对应轮次 | 说明 |', '|---|---|---|---|---|'];
rows.forEach((r, i) => {
  table.push(`| ${i + 1} | \`${r.h}\` | ${r.d} | ${roundOf(r.d, r.s)} | ${r.s.slice(0, 60)} |`);
});

const reBlock = new RegExp(
  '(### 3\\.2 逐笔明细[^\\n]*\\n\\n)([\\s\\S]*?)(\\n> 表由 `tools/update-history\\.mjs`[\\s\\S]*?\\n\\n)(### 3\\.3)'
);
const note = '> 表由 `tools/update-history.mjs` 从 `git log dcf327f..HEAD` 生成；';
const block = `${table.join('\n')}\n\n${note}\n`;
const full = `${table.join('\n')}\n\n${note}\n`;

let text = readFileSync(FILE, 'utf8');

// 顶部汇总与章节标题里的提交数
const total = rows.length;
text = text.replace(/(\| \*\*第二段 · 国赛阶段\*\* \| `dcf327f` 之后 → `HEAD` \| )\*\*\d+\*\*/, `$1**${total}**`);
text = text.replace(/## 三、第二段：国赛阶段（\d+ 个提交/, `## 三、第二段：国赛阶段（${total} 个提交`);
text = text.replace(/\*\*\d+ 个提交全部来自/, `**${total} 个提交全部来自`);

// 3.2 表格段落
const m = text.match(reBlock);
if (!m) {
  console.error('未能在 HISTORY.md 里定位 3.2 表格段（检查标题与脚注是否被改动）');
  process.exit(1);
}
const rebuilt = `${m[1]}${m[2].split('\n')[0] ? full : full}${m[4]}`.replace(
  /(### 3\.2[^\n]*\n\n)[\s\S]*?(\n\n### 3\.3)/,
  `$1${full}$2`
);
const next = text.replace(/(### 3\.2[^\n]*\n\n)[\s\S]*?(\n\n### 3\.3)/, `$1${full}$2`);

// 是否已是最新
const same = next === readFileSync(FILE, 'utf8');
if (CHECK_ONLY) {
  if (same) {
    console.log(`✅ HISTORY 的国赛段表格与 git log 一致（${total} 个提交）`);
    process.exit(0);
  }
  console.error(`❌ HISTORY 的国赛段表格已过期（应为 ${total} 个提交）——请跑 node tools/update-history.mjs`);
  process.exit(1);
}

if (same) {
  console.log(`已是最新（${total} 个提交），无需改动`);
} else {
  writeFileSync(FILE, next, 'utf8');
  console.log(`已重写 HISTORY.md 的 3.2 表格：${total} 个提交`);
}
