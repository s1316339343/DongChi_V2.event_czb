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
 *   6. 文档里的数字与代码一致（用例数、菜品数）—— 这类不一致最伤"证据化"的可信度
 *   7. Prompt 快照与 MANIFEST.json 的哈希一致（证明导出后未被手改）
 *   8. demo/index.html 内联的菜品数与菜品库一致（防止复现台过期后仍然对外展示）
 *   9. AI 常量唯一真源：AiTypes 之外的 AI 模块不得重新声明同名常量（防止拆分后数值漂移）
 *
 * 用法：node scripts/verify.mjs
 * 退出码：0 通过，1 失败
 */

import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { execFileSync, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import crypto from 'node:crypto';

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
  // B5：技术文档.pdf 是提交物本体（index.html 有 5 处链接指向它），已改为入库；
  // 这里只拦 .docx 这个可重生成的中间产物。
  { re: /(^|\/)技术文档\.docx$/, why: '可重生成的文档导出中间产物' },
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

let dishCount = 0;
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
    dishCount = dishNames.size;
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


// ---------- 6. 文档数字与代码一致性 ----------
// 为什么单列一项：这个项目最大的卖点是"证据化"，而数字对不上恰恰最伤这个形象
// （历史上 README 写 9 个用例、技术文档写 12 个，实际是 8 + 11）。
const DOC_FILES = ['README.md', '技术文档.md', '应用介绍.md'];
const countIt = (p) => (fs.existsSync(p) ? (fs.readFileSync(p, 'utf8').match(/^\s+it\(/gm) || []).length : -1);

/** 扫一个测试目录下所有 *.test.ets（排除聚合入口），统计 it() 总数。
 *  早期这里把两个文件名写死，结果新增测试文件门禁完全看不见 —— 文档少写用例也照样通过。
 *  门禁的价值在于"新增文件也不会漏"。 */
function countDir(dir) {
  if (!fs.existsSync(dir)) return -1;
  let total = 0;
  for (const name of fs.readdirSync(dir)) {
    if (!name.endsWith('.test.ets') || name === 'List.test.ets') continue;
    total += Math.max(0, countIt(path.join(dir, name)));
  }
  return total;
}

// 设备侧用例：把所有 *.test.ets 都算进来。
// 早期这里只统计 AiPipelineTest.test.ets，结果新增 ClarityTest 后门禁完全看不见它
// —— 文档少写 10 个用例也照样通过。门禁的价值在于"新增文件也不会漏"，所以改成扫目录。
const deviceIt = countDir(path.join(ROOT, 'entry/src/ohosTest/ets/test'));
const localIt = countDir(path.join(ROOT, 'entry/src/test'));
const allowedCase = new Set([localIt, deviceIt, localIt + deviceIt]);
const numProblems = [];

for (const name of DOC_FILES) {
  const p = path.join(ROOT, name);
  if (!fs.existsSync(p)) continue;
  const text = fs.readFileSync(p, 'utf8');
  text.split('\n').forEach((line, i) => {
    const where = name + ':' + (i + 1);
    // 用例数量：允许 本地 / 设备 / 合计 三种口径，其它数字一律视为与代码不符
    for (const m of line.matchAll(/(\d+)\s*个用例/g)) {
      if (!allowedCase.has(Number(m[1]))) {
        numProblems.push(where + ' 写"' + m[1] + ' 个用例"，与代码不符（本地 ' + localIt + ' + 设备 ' + deviceIt + '）');
      }
    }
    // 菜品数量：只查 3 位以上数字 + "道"，避免把"3 道菜"这类正文表述当成数据
    for (const m of line.matchAll(/(\d{3,})\s*道/g)) {
      if (dishCount > 0 && Number(m[1]) !== dishCount) {
        numProblems.push(where + ' 写"' + m[1] + ' 道"，实际菜品库 ' + dishCount + ' 道');
      }
    }
  });
}
if (numProblems.length > 0) {
  for (const p of numProblems) fail('文档数字与代码不一致：' + p);
} else {
  ok('文档数字一致：用例 ' + localIt + ' + ' + deviceIt + ' = ' + (localIt + deviceIt) + '，菜品 ' + dishCount + ' 道');
}

// ---------- 9. AI 常量唯一真源 ----------
// 背景：E1 把 CloudAiService 拆成 AiTypes / AiHttpClient / AiResponseValidator / CloudAiService 四个模块。
// 拆分最容易出的事故是"某个常量被复制了一份"——改一处忘另一处，线上行为就变了，
// 而这类不一致不会有任何编译错误。所以把"只允许在 AiTypes 里声明"做成门禁。
{
  const svcDir = path.join(ROOT, 'entry/src/main/ets/service');
  const aiFiles = ['AiHttpClient.ets', 'AiResponseValidator.ets', 'CloudAiService.ets'];
  const OWNED = ['CONNECT_TIMEOUT_MS', 'READ_TIMEOUT_MS', 'RESULT_COUNT', 'MAX_REASON_LEN'];
  const typesPath = path.join(svcDir, 'AiTypes.ets');
  const typesText = fs.existsSync(typesPath) ? fs.readFileSync(typesPath, 'utf8') : '';
  const problems = [];
  for (const constName of OWNED) {
    if (!new RegExp('export const ' + constName + '\\b').test(typesText)) {
      problems.push('AiTypes.ets 里缺少 export const ' + constName);
    }
    for (const file of aiFiles) {
      const p = path.join(svcDir, file);
      if (!fs.existsSync(p)) continue;
      const text = fs.readFileSync(p, 'utf8');
      if (new RegExp('^\\s*(export )?const ' + constName + '\\b', 'm').test(text)) {
        problems.push(file + ' 重复声明了 ' + constName + '（唯一真源在 AiTypes.ets）');
      }
    }
  }
  if (problems.length > 0) {
    for (const p of problems) fail('AI 常量不一致：' + p);
  } else {
    ok('AI 常量唯一真源（' + OWNED.length + ' 个常量只在 AiTypes.ets 声明）');
  }
}

// ---------- 7. Prompt 快照清单（是否被手改） ----------
const promptsDir = path.join(ROOT, 'AI-PROMPTS');
const manifestPath = path.join(promptsDir, 'MANIFEST.json');
if (fs.existsSync(manifestPath)) {
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  const manifestProblems = [];
  const seen = new Set();
  for (const item of manifest.files || []) {
    seen.add(item.path);
    const fp = path.join(promptsDir, item.path);
    if (!fs.existsSync(fp)) {
      manifestProblems.push('清单里的文件不存在：' + item.path);
      continue;
    }
    const text = fs.readFileSync(fp, 'utf8');
    const hash = crypto.createHash('sha256').update(text, 'utf8').digest('hex');
    if (hash !== item.sha256) manifestProblems.push('被手改过：' + item.path);
  }
  const extra = fs.readdirSync(promptsDir)
    .filter((x) => (x.endsWith('.md') || x.endsWith('.json')) && x !== 'MANIFEST.json' && !seen.has(x));
  for (const x of extra) manifestProblems.push('清单外多出文件：' + x);

  if (manifestProblems.length > 0) {
    for (const p of manifestProblems) fail('Prompt 快照与清单不一致：' + p);
  } else {
    ok('Prompt 快照与清单一致（' + (manifest.files || []).length + ' 个文件未被手改）');
  }
}

// ---------- 8. 复现台是否与菜品库同步 ----------
const demoFile = path.join(ROOT, 'demo/index.html');
if (fs.existsSync(demoFile)) {
  const html = fs.readFileSync(demoFile, 'utf8');
  const m = html.match(/const DISHES = (\[[\s\S]*?\]);\nconst SCENARIOS/);
  if (!m) {
    fail('demo/index.html 里找不到内联的 DISHES，无法确认是否过期（改完菜品库请重跑 build-demo.mjs）');
  } else {
    const inlineCount = (m[1].match(/"icon":/g) || []).length;
    if (dishCount > 0 && inlineCount !== dishCount) {
      fail('demo/index.html 已过期：内联 ' + inlineCount + ' 道，菜品库 ' + dishCount + ' 道 —— 请跑 node tools/eval/build-demo.mjs');
    } else {
      ok('复现台与菜品库同步（内联 ' + inlineCount + ' 道）');
    }
  }
}

// ---------- 9. 死代码：导出无人引用 / 文件无人 import ----------
// 为什么值得一条门禁：编译器不报、lint 也不报，只有主动扫描才发现。
// 扫描器本身把"框架引用（module.json5 的 Ability）"与"故意公开的数据位（D6 食材基准表）"列了白名单。
{
  const r = spawnSync(process.execPath, ['tools/scan-dead-code.mjs', '--json'], { encoding: 'utf8' });
  if ((r.stdout || '').trim() === '') {
    fail('死代码扫描器没有输出：' + (r.stderr || '').slice(0, 160));
  } else {
    try {
      const out = JSON.parse(r.stdout);
      const dead = out.deadSymbols || [];
      const orphan = out.unimportedFiles || [];
      if (dead.length === 0 && orphan.length === 0) {
        ok('无死代码（扫描 ' + out.scannedFiles + ' 个文件 / ' + out.exportedSymbols + ' 个导出符号）');
      } else {
        const sample = dead.map((d) => d.name).concat(orphan).slice(0, 3).join('、');
        fail('死代码：' + dead.length + ' 个无用导出 / ' + orphan.length + ' 个孤儿文件（如 ' + sample + '）');
      }
    } catch (e) {
      fail('死代码扫描结果无法解析：' + String(e).slice(0, 120));
    }
  }
}

// ---------- 10. 形态规则两侧一致（App 与评测不能分叉） ----------
// 为什么值得一条门禁：形态判定直接决定"三道菜是否不同形态"这条承诺。
// App 与评测各有一份字面量，任何一侧改了另一侧没改，评测就不再反映 App 的真实行为。
{
  const evalSrc = fs.readFileSync(path.join(ROOT, 'tools/eval/lib/engine.mjs'), 'utf8');
  const appSrc = fs.readFileSync(
    path.join(ROOT, 'entry/src/main/ets/service/RecommendService.ets'), 'utf8');
  const em = evalSrc.match(/export const FORM_RULES = \[([^\]]*)\]/);
  const am = appSrc.match(/FORM_RULES: string\[\] = \[([^\]]*)\]/);
  const norm = (s) => (s || '').replace(/\s+/g, '').replace(/"/g, "'");
  if (!em || !am) {
    fail('形态规则：App 或评测侧找不到 FORM_RULES 字面量');
  } else if (norm(em[1]) !== norm(am[1])) {
    fail('形态规则两侧不一致：评测与被测 App 会分叉（改一侧必须同步另一侧）');
  } else {
    ok('形态规则两侧一致（' + (em[1].split(':').length - 1) + ' 条规则）');
  }
}

// ---------- 门禁 12：零依赖回放可复现 ----------
// 「可复现」原先要求设备 + 账号 + 额度，评委做不到，只能靠信任。
// 现在用夹具做离线回放：不需要网络、不需要 Key，检索层重算 + 模型输出重过闸门，
// 与夹具不一致就报红。这条门禁保证回放通路不会因为后续改动悄悄失效。
{
  const fixtureDir = path.join(ROOT, 'tools/replay/data');
  const replayScript = path.join(ROOT, 'tools/replay/replay.mjs');
  if (!fs.existsSync(fixtureDir) || !fs.existsSync(replayScript)) {
    fail('零依赖回放：缺少 tools/replay/ 或夹具目录');
  } else {
    const fixtures = fs.readdirSync(fixtureDir).filter((f) => f.endsWith('.json'));
    if (fixtures.length === 0) {
      fail('零依赖回放：夹具目录为空（先跑 capture.mjs）');
    } else {
      const r = spawnSync(process.execPath, [replayScript, '--check'], {
        cwd: ROOT, encoding: 'utf8', env: { ...process.env, DASHSCOPE_API_KEY: '' }
      });
      if (r.status !== 0) {
        fail('零依赖回放不一致（' + fixtures.length + ' 个夹具）：' + ((r.stdout || '') + (r.stderr || '')).trim().slice(0, 200));
      } else {
        ok('零依赖回放一致（' + fixtures.length + ' 个夹具，无需网络与 API Key）');
      }
    }
  }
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
