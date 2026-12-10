#!/usr/bin/env node
/**
 * scan-dead-code.mjs — 找"导出但没人用"的符号与"没人 import"的文件
 *
 * 为什么需要它
 * -----------
 * 项目里有 60+ 个 .ets 文件，改一轮就可能留下孤儿：删了调用方却没删实现、
 * 抽了组件却只在一处用然后那处又改回去了。这类残留不会被编译器和 lint 抓到
 * （导出就是"合法被使用"），但会让评委在翻代码时觉得"没收拾"。
 *
 * 判定规则（保守）
 * -------------
 * 1. 只统计"被别的文件引用"的次数（同文件内使用不算，因为导出就是为了给别人用）；
 * 2. 引用形式包含 `Name(`、`Name.`、`Name;`、`Name,`、`Name>`、`Name[`、`: Name` 等常见写法；
 * 3. `main_pages.json` 里登记的页面文件视为"被路由引用"，不算孤儿；
 * 4. 只报告、不自动删——误删的成本远高于留着。
 *
 * 用法：node tools/scan-dead-code.mjs [--json]
 */
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = 'entry/src/main/ets';
const PAGES_JSON = 'entry/src/main/resources/base/profile/main_pages.json';

function walk(dir, out = []) {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    const st = statSync(p);
    if (st.isDirectory()) walk(p, out);
    else if (name.endsWith('.ets')) out.push(p);
  }
  return out;
}

// 消费者范围必须包含测试：很多导出只为单测而存在，只看 main 会大面积误报
const ROOTS = [ROOT, 'entry/src/test', 'entry/src/ohosTest/ets'];
const files = ROOTS.flatMap(r => (existsSync(r) ? walk(r) : []));
const sources = new Map();
for (const f of files) sources.set(f, readFileSync(f, 'utf8'));

// 路由登记的页面（相对 src/main/ets，去掉 .ets）→ 视为被引用
const routed = new Set();
if (existsSync(PAGES_JSON)) {
  const pages = JSON.parse(readFileSync(PAGES_JSON, 'utf8')).src || [];
  for (const p of pages) routed.add(p.replace(/^pages\//, 'pages/'));
}

// 只统计**具名**导出：export default 的函数在别处用别名导入，按函数名找引用会误报
const EXPORT_RE = /export\s+(?!default\b)(?:async\s+)?(function|class|interface|const|enum|struct|type)\s+([A-Za-z_$][\w$]*)/g;

const symbols = [];
for (const [file, src] of sources) {
  let m;
  EXPORT_RE.lastIndex = 0;
  while ((m = EXPORT_RE.exec(src)) !== null) {
    symbols.push({ file, kind: m[1], name: m[2] });
  }
}

/** 统计某符号在其他文件里出现次数 */
function refsOutside(name, self) {
  // 用词边界匹配，避免 Foo 命中 Foobar
  const re = new RegExp(`(^|[^\\w$.])${name.replace(/\$/g, '\\$')}([^\\w$]|$)`, 'g');
  let count = 0;
  const where = [];
  for (const [file, src] of sources) {
    if (file === self) continue;
    re.lastIndex = 0;
    if (re.test(src)) {
      count++;
      where.push(relative('.', file));
    }
  }
  return { count, where };
}

// 由框架引用的符号（module.json5 的 srcEntry / 测试聚合入口），不算死代码
const FRAMEWORK_SYMBOLS = new Set(['EntryAbility', 'EntryBackupAbility']);
// 故意保留的公开数据位（D6 食材基准表：等权威数据填入，页面无需改动）
const INTENTIONAL_PUBLIC = new Set(['IngredientBaseline', 'INGREDIENT_BASELINE', 'baselineOf']);

const dead = [];
for (const s of symbols) {
  const { count, where } = refsOutside(s.name, s.file);
  if (count === 0 && !FRAMEWORK_SYMBOLS.has(s.name) && !INTENTIONAL_PUBLIC.has(s.name)) {
    dead.push({ ...s, file: relative('.', s.file) });
  }
}

// Ability 入口由 module.json5 的 srcEntry 引用，不是 import，排除
const ABILITY_FILES = ['entryability/EntryAbility.ets', 'entrybackupability/EntryBackupAbility.ets'];

// 文件级：没人 import 且不是路由页
const fileLevel = [];
for (const [file] of sources) {
  const rel = relative(ROOT, file).replace(/\\/g, '/');
  const noExt = rel.replace(/\.ets$/, '');
  if (routed.has(noExt) || noExt === 'pages/Index') continue;
  if (ABILITY_FILES.includes(noExt + '.ets')) continue;
  // 测试聚合入口由 hypium 运行器直接加载（不 via import），不是孤儿
  if (/List\.test\.ets$/.test(rel)) continue;
  let imported = false;
  for (const [other, src] of sources) {
    if (other === file) continue;
    if (src.includes(`/${rel.split('/').pop().replace(/\.ets$/, '')}'`) ||
        src.includes(`/${rel.split('/').pop().replace(/\.ets$/, '')}"`)) {
      imported = true;
      break;
    }
  }
  if (!imported) fileLevel.push(rel);
}

const out = { scannedFiles: files.length, exportedSymbols: symbols.length, deadSymbols: dead, unimportedFiles: fileLevel };

if (process.argv.includes('--json')) {
  console.log(JSON.stringify(out, null, 2));
} else {
  console.log(`扫描 ${out.scannedFiles} 个 .ets 文件，${out.exportedSymbols} 个导出符号`);
  console.log('');
  if (dead.length === 0) {
    console.log('✅ 没有"导出但没人用"的符号');
  } else {
    console.log(`⚠️  ${dead.length} 个导出符号未被其他文件引用：`);
    for (const d of dead) console.log(`   ${d.kind.padEnd(9)} ${d.name.padEnd(28)} ${d.file}`);
  }
  console.log('');
  if (fileLevel.length === 0) {
    console.log('✅ 没有"没人 import"的文件');
  } else {
    console.log(`⚠️  ${fileLevel.length} 个文件未被任何文件 import（且不是路由页）：`);
    for (const f of fileLevel) console.log('   ' + f);
  }
  process.exitCode = dead.length + fileLevel.length > 0 ? 1 : 0;
}
