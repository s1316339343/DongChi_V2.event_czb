#!/usr/bin/env node
/**
 * verify.mjs — 仓库自检（CI 与本地共用）
 *
 * 为什么不是"在 CI 里跑 hvigor"：HarmonyOS 构建需要 DevEco Studio 自带的
 * SDK / hvigor / JBR，官方并没有提供可直接用于 GitHub 托管 runner 的镜像。
 * 硬写一个必然失败的 build job 只是装饰。因此本脚本只做**在任何环境都能真跑**的
 * 静态校验，构建留给带 DevEco 的机器或 self-hosted runner（见 .github/workflows）。
 *
 * 校验项：
 *   1. 仓库里没有构建产物 / 签名材料 / 本地密钥
 *   2. 所有 JSON、JSON5 配置可解析
 *   3. 菜品库与详情表数量对齐、菜名一一对应（数据一致性）
 *   4. 源码里没有 console.*（应统一走 Logger，否则 release 的 -remove-log 会删光日志）
 *   5. 源码里没有硬编码的 http(s) 密钥形态（sk-...）
 *
 * 用法：node scripts/verify.mjs
 * 退出码：0 通过，1 失败
 */

import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// 用 fileURLToPath 而不是 import.meta.dirname：后者要 Node 20.11+，
// 而 DevEco Studio 自带的 node 是 18.x，直接用会直接崩在模块加载阶段。
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const failures = [];
const notes = [];

function fail(msg) {
  failures.push(msg);
}

function ok(msg) {
  notes.push(msg);
}

/**
 * 取出**已纳入版本库**的文件列表。
 *
 * 「不该入库」这条必须基于 git 索引判断，而不是扫文件系统：
 * local.properties、env.local.*、signing-config.local.json 这类文件
 * 本来就该存在于本地开发机（已被 .gitignore 忽略），扫盘会误报。
 * 只有在拿不到 git 的环境里才退化为扫盘。
 */
function trackedFiles() {
  try {
    const out = execFileSync('git', ['ls-files', '-z'], { cwd: ROOT, encoding: 'utf8' });
    // 过滤掉"已在工作区删除但尚未提交"的条目：
    // 它们其实已经不在文件树里了，本地自检不应因此报错（CI 是干净检出，结果一致）。
    return out.split('\0')
      .filter(Boolean)
      .map((p) => path.join(ROOT, p))
      .filter((p) => fs.existsSync(p));
  } catch {
    ok('未检测到 git，跳过「不该入库」检查');
    return [];
  }
}

/** 递归收集文件，跳过依赖与构建目录（用于内容类检查） */
function walk(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (['node_modules', 'oh_modules', 'build', '.git', '.hvigor', '.idea', '.test', '.preview']
      .includes(entry.name)) {
      continue;
    }
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walk(full, out);
    } else {
      out.push(full);
    }
  }
  return out;
}

const files = walk(ROOT);
const rel = (p) => path.relative(ROOT, p).split(path.sep).join('/');

// ---------- 1. 不该入库的文件（只查 git 索引） ----------
const forbidden = [
  { re: /(^|\/)ai-config\.local\.json$/, why: '本地 AI 密钥文件' },
  { re: /\.(p12|p7b|cer)$/, why: '签名证书/密钥库' },
  { re: /(^|\/)signing-config\.local\.json$/, why: '本地签名口令' },
  { re: /\.(hap|hsp)$/, why: '构建产物' },
  { re: /(^|\/)build\//, why: '构建目录' },
  { re: /(^|\/)local\.properties$/, why: '本机 SDK 路径' },
  { re: /(^|\/)env\.local\./, why: '本机环境变量' },
  { re: /(^|\/)技术文档\.(pdf|docx)$/, why: '可生成的文档导出产物' },
];
const tracked = trackedFiles();
for (const f of tracked) {
  const r = rel(f);
  for (const rule of forbidden) {
    if (rule.re.test(r)) {
      fail(`不该入库的文件（${rule.why}）：${r}`);
    }
  }
}
if (tracked.length > 0) {
  ok(`已检查 ${tracked.length} 个受控文件，未发现构建产物 / 签名材料 / 本地密钥`);
}

// ---------- 2. JSON / JSON5 可解析 ----------
// JSON5 允许注释与尾逗号，这里做一个最小归一化后再 parse，
// 目的是抓"手改配置把括号写坏"这类低级错误，而不是完整实现 JSON5。
function stripJson5(text) {
  let out = '';
  let inStr = false;
  let quote = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    const n = text[i + 1];
    if (inStr) {
      out += c;
      if (c === '\\') { out += n ?? ''; i++; continue; }
      if (c === quote) inStr = false;
      continue;
    }
    if (c === '"' || c === "'") { inStr = true; quote = c; out += c; continue; }
    if (c === '/' && n === '/') { while (i < text.length && text[i] !== '\n') i++; out += '\n'; continue; }
    if (c === '/' && n === '*') { i += 2; while (i < text.length && !(text[i] === '*' && text[i + 1] === '/')) i++; i++; continue; }
    out += c;
  }
  // 去尾逗号
  return out.replace(/,(\s*[}\]])/g, '$1');
}

let jsonChecked = 0;
for (const f of files) {
  if (!/\.json5?$/.test(f)) continue;
  const r = rel(f);
  const text = fs.readFileSync(f, 'utf8');
  try {
    JSON.parse(stripJson5(text));
    jsonChecked++;
  } catch (e) {
    fail(`JSON 解析失败：${r} — ${e.message}`);
  }
}
ok(`JSON/JSON5 配置全部可解析（${jsonChecked} 个）`);

// ---------- 3. 菜品库与详情表一致性 ----------
const dishesDir = path.join(ROOT, 'entry/src/main/ets/service');
const dishShards = fs.readdirSync(dishesDir).filter((n) => /^LocalDishes_\d+\.ets$/.test(n));
const detailFile = path.join(dishesDir, 'DishDetailData.ets');

if (dishShards.length === 0 || !fs.existsSync(detailFile)) {
  fail('找不到菜品库分片或详情数据文件');
} else {
  const dishNames = new Set();
  for (const shard of dishShards) {
    const text = fs.readFileSync(path.join(dishesDir, shard), 'utf8');
    for (const m of text.matchAll(/\n\s*name: '([^']+)'/g)) dishNames.add(m[1]);
  }
  const detailText = fs.readFileSync(detailFile, 'utf8');
  const detailNames = new Set();
  const indexBlock = detailText.match(/const DETAIL_INDEX: Record<string, DetailEntry> = \{([\s\S]*?)\n\};/);
  if (!indexBlock) {
    fail('详情数据里找不到 DETAIL_INDEX，无法校验一致性');
  } else {
    for (const m of indexBlock[1].matchAll(/'([^']+)': \{ method:/g)) detailNames.add(m[1]);
  }

  const missingDetail = [...dishNames].filter((n) => !detailNames.has(n));
  const orphanDetail = [...detailNames].filter((n) => !dishNames.has(n));
  if (missingDetail.length > 0) fail(`有 ${missingDetail.length} 道菜缺详情：${missingDetail.slice(0, 5).join('、')}`);
  if (orphanDetail.length > 0) fail(`详情表有 ${orphanDetail.length} 条孤儿记录：${orphanDetail.slice(0, 5).join('、')}`);
  if (missingDetail.length === 0 && orphanDetail.length === 0) {
    ok(`菜品数据一致：${dishNames.size} 道菜 ⇄ ${detailNames.size} 条详情一一对应`);
  }
}

// ---------- 4/5. 源码卫生 ----------
const etsFiles = files.filter((f) => f.endsWith('.ets'));
let consoleHits = [];
let keyHits = [];
for (const f of etsFiles) {
  const r = rel(f);
  if (r.endsWith('/Logger.ets')) continue;
  const text = fs.readFileSync(f, 'utf8');
  text.split('\n').forEach((line, i) => {
    if (/\bconsole\.(log|info|warn|error|debug)\s*\(/.test(line)) consoleHits.push(`${r}:${i + 1}`);
    if (/\bsk-[A-Za-z0-9]{16,}/.test(line)) keyHits.push(`${r}:${i + 1}`);
  });
}
if (consoleHits.length > 0) {
  fail(`源码里仍有 console.* 调用（应改用 Logger）：${consoleHits.slice(0, 5).join(', ')}${consoleHits.length > 5 ? ` 等 ${consoleHits.length} 处` : ''}`);
} else {
  ok('源码已统一使用 Logger，无 console.* 残留');
}
if (keyHits.length > 0) {
  fail(`源码中发现疑似明文 API Key：${keyHits.join(', ')}`);
} else {
  ok('源码中未发现明文 API Key');
}

// ---------- 输出 ----------
console.log('=== 仓库自检 ===');
for (const n of notes) console.log(`  ✅ ${n}`);
if (failures.length > 0) {
  console.log('');
  for (const f of failures) console.log(`  ❌ ${f}`);
  console.log(`\n自检失败：${failures.length} 项`);
  process.exit(1);
}
console.log('\n自检通过。');
