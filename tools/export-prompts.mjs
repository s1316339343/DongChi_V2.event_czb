#!/usr/bin/env node
/**
 * export-prompts.mjs — 把 DSH 会话日志导出成可提交的 Prompt 快照
 *
 * 背景
 * ----
 * 赛道要求提交"AI 对话历史导出的 Prompt 历史快照"，且需包含至少 3 个核心功能迭代的
 * 完整 Prompt 链（Prompt 提问 + AI 的修改建议 + 开发者如何引导 AI 修 Bug）。
 *
 * 本脚本从 DSH 的会话日志（`session.v4.jsonl.zstd`，多帧 zstd，每帧对应一次追加）里
 * 还原真实对话，按开发阶段切分成若干条链，输出 Markdown。
 * 输出内容**不做润色**：用户提示词逐字保留，AI 结论按原文截断，工具动作按实际调用记录。
 *
 * 用法
 * ----
 *   node tools/export-prompts.mjs --session <session.v4.jsonl.zstd> --out AI-PROMPTS
 *
 * 脱敏
 * ----
 * 导出时自动打码：API Key（sk-…）、邮箱、本机用户名路径。
 * 打码是唯一的改写，且只影响凭据与个人信息，不影响对话内容。
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

// ---------------------------------------------------------------- zstd 解帧

const ZSTD_MAGIC = Buffer.from([0x28, 0xb5, 0x2f, 0xfd]);

/** DSH 每追加一次就写一个独立 zstd 帧，因此需要按 magic 切开后逐帧解压 */
function decompressSession(buf) {
  const starts = [];
  let i = 0;
  while (true) {
    const p = buf.indexOf(ZSTD_MAGIC, i);
    if (p < 0) break;
    starts.push(p);
    i = p + 4;
  }
  if (starts.length === 0) return zlib.zstdDecompressSync(buf);
  const parts = [];
  for (let k = 0; k < starts.length; k++) {
    const slice = buf.subarray(starts[k], k + 1 < starts.length ? starts[k + 1] : buf.length);
    try {
      parts.push(zlib.zstdDecompressSync(slice));
    } catch {
      // 帧边界误判时跳过该段，不影响其余帧
    }
  }
  return Buffer.concat(parts);
}

// ---------------------------------------------------------------- 脱敏

const REDACTIONS = [
  // API Key：sk-ws-xxx / sk-xxx
  [/sk-[A-Za-z0-9._-]{12,}/g, 'sk-***REDACTED***'],
  // 邮箱（排除 git@github.com / git@gitee.com 这类 SSH 地址，否则会把远程地址打坏）
  [/[A-Za-z0-9._%+-]+@(?!github\.com|gitee\.com)[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '***@***'],
  // 本机用户名
  [/C:\\Users\\[^\\\s"]+/g, 'C:\\Users\\<user>'],
];

function redact(text) {
  let out = text;
  for (const [re, rep] of REDACTIONS) out = out.replace(re, rep);
  return out;
}

// ---------------------------------------------------------------- 读取会话

const NOISE_PREFIXES = [
  'Current runtime context',
  'This is an automatically generated checkpoint',
  'The approval policy changed',
  'background job ',
  'Agent ',
  'Background subagent ',
];

function isNoise(text) {
  if (text.indexOf('<system-reminder>') >= 0) return true;
  return NOISE_PREFIXES.some((p) => text.startsWith(p));
}

/** 本地时间（UTC+8）格式化，与开发者实际所在时区一致 */
function bj(ms) {
  return new Date(ms + 8 * 3600e3).toISOString().replace('T', ' ').slice(0, 19);
}

function readTurns(file) {
  const raw = fs.readFileSync(file);
  const text = (file.endsWith('.zstd') ? decompressSession(raw) : raw).toString('utf8');
  const lines = text.split('\n').filter((l) => l.trim().length > 0);

  const turns = [];
  let cur = null;

  for (const line of lines) {
    let rec;
    try {
      rec = JSON.parse(line);
    } catch {
      continue;
    }
    const d = rec.data || {};
    switch (rec.type) {
      case 'turn/start':
        cur = { turn: d.turn, start: rec.time, end: null, user: [], ai: [], tools: [] };
        turns.push(cur);
        break;
      case 'user/message': {
        if (!cur) break;
        const kind = d.source && d.source.kind;
        if (kind !== 'user') break;
        const body = (d.content || [])
          .filter((c) => c.type === 'text')
          .map((c) => c.text)
          .join('\n')
          .trim();
        if (!body || isNoise(body)) break;
        cur.user.push(body);
        break;
      }
      case 'assistant/message': {
        if (!cur) break;
        for (const c of (d.message && d.message.content) || []) {
          if (c.type === 'text' && c.text && c.text.trim()) cur.ai.push(c.text.trim());
        }
        break;
      }
      case 'tool/call': {
        if (!cur) break;
        let args = {};
        try {
          args = JSON.parse(d.arguments || '{}');
        } catch {
          args = {};
        }
        cur.tools.push({ name: d.name, args });
        break;
      }
      case 'turn/end':
        if (cur) cur.end = rec.time;
        break;
      default:
        break;
    }
  }
  return turns;
}

// ---------------------------------------------------------------- 工具动作摘要

const PROJECT_ROOTS = [
  'D:\\Work\\chuanzhibei-working\\DongChi_V2.event_czb\\',
  'D:\\codeProject\\DongChi_D2.0.1\\',
  'D:\\codeProject\\dongchi\\',
  'C:\\Users\\13163\\Documents\\deepseek-harness\\default-workspace\\DongChi_D2.0.1\\',
];

/** 把绝对路径压成仓库内相对路径，便于读者对照提交 */
function toRel(p) {
  if (!p) return '';
  let s = String(p);
  for (const root of PROJECT_ROOTS) {
    if (s.startsWith(root)) return s.slice(root.length).replace(/\\/g, '/');
  }
  const m = s.match(/(?:DongChi_D2\.0\.1|DongChi)[\\/](.*)$/);
  return m ? m[1].replace(/\\/g, '/') : s.replace(/\\/g, '/');
}

function summarizeTool(t) {
  const a = t.args || {};
  switch (t.name) {
    case 'write':
    case 'edit':
      return `\`${t.name}\` → \`${toRel(a.file_path)}\``;
    case 'read':
      return `\`read\` → \`${toRel(a.file_path)}\``;
    case 'grep':
      return `\`grep\` → \`${toRel(a.path) || '.'}\` /${String(a.pattern || '').slice(0, 40)}/`;
    case 'glob':
      return `\`glob\` → ${String(a.pattern || '').slice(0, 40)}`;
    case 'pwsh': {
      const desc = a.description || '';
      const cmd = String(a.command || '').replace(/\s+/g, ' ').slice(0, 80);
      return `\`pwsh\` → ${desc ? desc : cmd}`;
    }
    case 'subagent':
    case 'subagent_fork':
      return `\`${t.name}\` → ${String(a.description || '').slice(0, 50)}`;
    case 'web_search':
      return '`web_search`（检索赛事/文档资料）';
    case 'web_fetch':
      return `\`web_fetch\` → ${String(a.url || '').slice(0, 60)}`;
    case 'present':
      return '`present`（产出文件）';
    case 'skill':
      return `\`skill\` → ${String(a.name || '')}`;
    default:
      return `\`${t.name}\``;
  }
}

const FILE_TOOLS = new Set(['write', 'edit']);

// ---------------------------------------------------------------- 链定义

const CHAINS = [
  {
    file: '01-代码审计与批量修复.md',
    title: '① 代码审计与批量修复（2026-10-13）',
    turns: [1],
    intent:
      '用一句"把这个项目给我优化一下"启动。这一轮的价值不在改了什么，而在于**如何把模糊指令变成可验收的任务**：' +
      'AI 先建立构建基线，再并行派三份只读审计（服务层 / 页面层 / 数据层），要求每条结论给出文件+行号+原文，' +
      '最后按严重度分批修复并逐轮编译验证。',
    takeaway:
      '- 约束性提示：要求"文件+行号+原文"，把 AI 从"泛泛建议"逼到"可核对事实"\n' +
      '- 并行上下文：三份审计互不污染，各自只读一个层面\n' +
      '- 验收闭环：每个修复批次都要过一遍 hvigor 编译',
  },
  {
    file: '02-架构诊断与AI重构.md',
    title: '② 架构诊断 → 检索增强重构（2026-10-14 ~ 10-15）',
    turns: [2, 3, 4, 5],
    intent:
      '开发者先问"我这样能获奖吗"，AI 没有给鼓励式回答，而是用代码证据指出 AI 能力是"一次裸调用"、' +
      '技术深度不足，并把它推导成根因：**把「约束求解」和「语义理解」交给了同一个组件**。' +
      '这条结论直接决定了后面的三段式架构。随后接入阿里云百炼，把方案落地成 CloudAiService + RecommendService。',
    takeaway:
      '- 先证伪再给方案：不被"能不能获奖"带着走，先判断当前实现到底处在什么水平\n' +
      '- 根因推导：幻觉/约束违反/事实失真三个症状背后是同一个架构错误\n' +
      '- 方案落地：把"硬约束交给确定性代码，模型只做语义"写成可检查的代码边界',
  },
  {
    file: '03-端到端验证与可追溯性.md',
    title: '③ 端到端验证与可追溯性（2026-10-15）',
    turns: [6, 7, 8, 9, 10],
    intent:
      'AI 接入完成后的验收：不是跑一个成功样例，而是构造边界场景（严格忌口、极紧预算、幻觉压力测试、无效密钥），' +
      '逐个确认真实行为；随后对照赛事评分标准补"流程可追溯与真实性"。',
    takeaway:
      '- 对抗性验证：主动构造"模型最可能越界"的输入\n' +
      '- 降级路径必须实测：无效密钥要真的走到本地引擎，而不是理论上会\n' +
      '- 用赛事标准反推工程缺口，而不是凭感觉补功能',
  },
  {
    file: '04-密钥治理与公开发布.md',
    title: '④ 密钥治理与公开发布（2026-10-17）',
    turns: [11, 12, 13, 14],
    intent:
      '开源前的安全整改：把入库的签名口令与 API Key 从代码与历史里移除，改为本地私有注入，' +
      '并给出"删除历史中的密钥"的可复现步骤；之后发布公开仓库并自查文档口径。',
    takeaway:
      '- 密钥不入库是可验证的：`.gitignore` + `git ls-files` 双向自查\n' +
      '- 历史里的密钥要一起处理，只删当前文件是无效的\n' +
      '- 发布前自查文档与实现是否一致（本轮即发现并修正了多处口径错位）',
  },
  {
    file: '05-目标校准与国赛清单.md',
    title: '⑤ 目标校准与清单生成（2026-12-04 ~ 12-05）',
    sessionHint: 'national',
    turns: [1, 2, 3, 4, 5],
    intent:
      '省赛 78 分、赛道第一 90 分。这一段的起点是「我还能不能拿奖」，终点是一份可执行清单：' +
      '先把评分表逐项对到证据（哪一格是 0 分、哪一格只有自述），再把外部评审意见与代码实证合并。' +
      '过程中两次否掉了看起来对、但经不起核对的主意。',
    takeaway:
      '- 先校准再加分：赛前自估 80、实际 78，于是所有目标按「内部估分 −2」下调\n' +
      '- 两份意见合并不是取并集：线性相加的分数模型是错的，加权表按维度封顶\n' +
      '- 否决也是产出：被否掉的建议各自附了代码证据（全项目只有 1 处未使用的 @ohos.router 导入等）',
  },
  {
    file: '06-评测体系落地.md',
    title: '⑥ 评测体系落地：40 场景 + 120 条 gold（2026-12-05）',
    sessionHint: 'national',
    turns: [6, 7, 8, 9, 10, 11, 12, 13],
    intent:
      '把「AI 到底有没有用」变成可测量的东西：固定 40 个场景、人工标注每场景 3 道合理菜、' +
      '三个方案共用一套规则、一条命令出表。这一段里也有真实的协作摩擦：' +
      '把 PowerShell 命令粘进 cmd、把 gold 填成库里没有的菜名、用例数改动后文档没跟上。',
    takeaway:
      '- 打分之前先固定输入：场景集与 gold set 先入库，再谈优劣\n' +
      '- 标注工具替人做机械部分：合法池由脚本按硬约束算好，人只做「合不合理」的判断\n' +
      '- 新门禁上线第一天就抓到漂移：本地用例 8→9，而三份文档仍写 19',
  },
  {
    file: '07-首跑失败与三处修复.md',
    title: '⑦ 首跑失败、三处修复与结论翻转（2026-12-05）',
    sessionHint: 'national',
    turns: [14, 15, 16, 17, 18],
    intent:
      '第一次拿到三方案对照：规则 0.133、重排 0.072、裸调用 0.008。下面几轮是逐个把' +
      '「为什么重排更差」拆开：先发现最高分并列 50 道（推荐其实是按文件顺序取前 3），' +
      '再发现 S19 的候选里 4 道排骨汤而模型返回三道排骨汤，最后用 --dish-order 把' +
      '「人工热门度先验」这个混杂因素摘出来。',
    takeaway:
      '- 一次运行不下结论：同一配置两次 0.100 / 0.067，temperature=0.3\n' +
      '- 失败记录要进代码注释：同分取便宜导致 0.133→0.042，这条写在排序函数里\n' +
      '- 修完也可能不涨分：形态数 1.65→1.76，recall 仍然 0.072',
  },
  {
    file: '08-复现台与双仓发布.md',
    title: '⑧ 复现台、双仓与签名包（2026-12-05）',
    sessionHint: 'national',
    turns: [19, 20, 21, 22, 23, 24, 25, 26],
    intent:
      '评分表第一维是「评委可一键复现」，而作品是鸿蒙原生 App —— 评委没有 DevEco 与设备就永远跑不起来。' +
      '这一段把这条从 0 补到可用：单文件复现台（双击即开）、README 60 秒路径、' +
      'Gitee 镜像与发行版两个附件，以及一个 bundleName 不匹配但仍能安装的签名包。',
    takeaway:
      '- 交付物要按「评委手里有什么」设计，而不是按「我有什么」\n' +
      '- 签名失败不是放弃的理由：先查清 .p7b 绑定的 bundleName，再决定改包名还是换 profile\n' +
      '- 主动披露差异：演示包 bundleName 是 com.example.dongchi、源码是 cn.dongchi.app，写进已知局限',
  },
  {
    file: '09-文档重出与优先级冻结.md',
    title: '⑨ 文档重出与优先级冻结（2026-12-05）',
    sessionHint: 'national',
    turns: [27, 28, 29],
    intent:
      '把前八条链的结论写成技术文档第九章，再重出不超过 30 页的 PDF；最后把剩余工作排成' +
      '「不写日期、只定先后」的优先级表，并把「作者个人审查」设为封包前唯一的人工闸门。',
    takeaway:
      '- 排版也是内容：表格跨页被切开、续页数值列为空，读者会理解成数据缺失\n' +
      '- 门禁会抓到作者自己：举例里写了 498 道 / 12 个用例，被文档数字检查判为漂移\n' +
      '- 排期不写日期：只定先后，并把「改代码就要重录视频」写成硬约束',
  },
  {
    file: '09b-功能组落地A到F.md',
    title: '⑨b 功能组落地：A/B/C/D/E/F 组逐批实施（2026-12-10）',
    turns: [30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50],
    sessionHint: 'uphase',
    intent:
      '把国赛冲刺清单里的 A–F 组按优先级逐批落地：首次启动引导、空状态、错误翻译、真实数据回流、' +
      '性能与工作量核实、表单校验等。每一轮都是"做完一批 → 立即勾选清单 → 再推下一批"的节奏。',
    takeaway:
      '- **清单驱动开发**：每批完成即更新清单条目，避免"做过又忘记"\n' +
      '- 用真实数据替换推演值：问卷/任务测试/7 天日志都是这一阶段接入的\n' +
      '- 反复出现的一句话是"先做能验收的，再谈好看的"',
  },
  {
    file: '09c-冲刺清单S1到S12.md',
    title: '⑨c 冲刺清单 S1–S12：目标校准到同口径复跑（2026-12-10）',
    turns: [52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66],
    sessionHint: 'uphase',
    intent:
      '围绕"把分数做上去"列出的 S 系列待办逐条执行：真实数据接入、工具调用闸门、偏好画像、' +
      '形态口径修复与全臂复跑。中间有一次关键的方法论提问——"用推演记录并标注模拟数据行不行"，' +
      '结论是不行，必须拿真实数据。',
    takeaway:
      '- **口径比数字重要**：形态判定从"后缀"改为"有序规则"后，规则臂形态数 1.67→2.30，但覆盖率降 14%，这是取舍\n' +
      '- 一次真实的翻车被记进文档：llm 臂统计代码变量名写错，整臂被记成"0% 解析"，修完回到 97%\n' +
      '- 结论：**任何"异常差"的数字，先怀疑测量工具**',
  },
  {
    file: '10-真机走查与返回栏根因.md',
    title: '⑩ 真机走查 → 返回栏"消失"的根因（2026-12-10）',
    turns: [67, 69, 70, 72, 73, 74, 75, 76, 77, 78],
    sessionHint: 'uphase',
    intent:
      '用 16 张真机截图做验收，而不是凭"编译通过"下结论。第一轮我判断是"组件不渲染"，' +
      '连改四版都没解决；转折点是开发者换了台设备再截一张图，顶部露出半截「返回」——' +
      '真因是**页面头部没有避让状态栏**（缺 margin top 40），不是渲染失败。',
    takeaway:
      '- **先要对照证据，再改代码**：同一页面在两台设备上的截图差异，比四次代码猜测值钱\n' +
      '- 我在这条链里犯了三次同类错误：只看编译、武断认为组件失效、一次改 9 页；都记录在原话里\n' +
      '- 最终做法：一次只改一页、改完等一张真机截图，再推下一个',
  },
  {
    file: '11-模型额度故障与降级处置.md',
    title: '⑪ 运行期故障：模型额度耗尽与降级（2026-12-10）',
    turns: [80, 82],
    sessionHint: 'uphase',
    intent:
      '演示前额度耗尽，App 直接不可用。没有"重启一下试试"，而是用同一把 Key 逐模型探测，' +
      '拿到确切错误码（403 AllocationQuota.FreeTierOnly），据此把默认模型切到实测可用的 qwen-plus，' +
      '并把该错误翻译成"告诉用户下一步做什么"。',
    takeaway:
      '- 用**错误码**定性，而不是用现象猜：403/429/404 三条路径含义完全不同\n' +
      '- 产品化动作：把"无权访问"改写成"关闭「仅使用免费额度」或充值，也可改用 qwen-plus"\n' +
      '- 这条故障后来直接催生了 U18 的降级注入演练',
  },
  {
    file: '12-界面细节收敛U2到U11.md',
    title: '⑫ 界面细节收敛：U2–U11（2026-12-10 ~ 12-11）',
    turns: [86, 87, 88, 89, 90, 91, 92, 93, 94, 96],
    sessionHint: 'uphase',
    intent:
      '把真机走查列出的 12 条缺陷逐条修掉：食材标签选中后换行跳动、推荐页顶部四块挤占首屏、' +
      '图表文字过小、补充说明排布、按钮配色与禁用态等。每次只动一个点，改完由开发者截图验收。',
    takeaway:
      '- **"点一下标签换行"的根因是缺位宽度**：未选中时 ✓ 宽度为 0，选中后多 13vp → 整行重排\n' +
      '- **"图表字太小"的根因是单位用错**：Canvas 里写 `17px` 是设备像素，约等于 5vp\n' +
      '- 两次返工教训：改布局要扫全区域同类写法（我只改了 margin=16 的卡片，漏了 20 的）',
  },
  {
    file: '13-证据工程零依赖回放与提示词对照.md',
    title: '⑬ 证据工程：零依赖回放 + 提示词 A/B + 扩样本（2026-12-11）',
    turns: [98, 99, 100, 101],
    sessionHint: 'uphase',
    intent:
      '把"评委无法复现"这件事真正解决：录一次真实模型响应做回放夹具（无网络、无 Key、无设备即可重演整条链路）；' +
      '再做提示词 A/B（60 场景配对、双侧符号检验）；最后把问卷从 N=30 扩到 50，并做两批一致性与分层检验。',
    takeaway:
      '- **可复现 = 不依赖作者环境**：回放而非"再跑一次"，并把它接进自检门禁\n' +
      '- **提示词 A/B 的结论是负结果**：加料版无收益且贵 30%，说明 v1 已饱和、瓶颈在检索层\n' +
      '- **样本扩了就要查一致性**：两批"买菜浪费"差 30 个百分点，如实分两批报，不合并掩盖',
  },
  {
    file: '14-降级路径注入实测.md',
    title: '⑭ 降级路径注入实测：9 条故障（2026-12-11）',
    turns: [102],
    sessionHint: 'uphase',
    intent:
      '"有降级代码"和"降级真的走过"是两件事。用本地 mock 服务把 401/403/429/非 JSON/幻觉菜名/超时/不可达 ' +
      '逐条注入，观测是否降级、耗时、以及用户会看到什么，产出实测表。',
    takeaway:
      '- **降级路径必须被触发过**，否则只是注释\n' +
      '- 最关键一条：模型编的菜名被闸门全部丢弃，**幻觉不会出现在界面上**\n' +
      '- 演练台只覆盖共享层；UI 文案是否如实出现仍由真机确认（已在链内写明）',
  },
];

// ---------------------------------------------------------------- 渲染

const MAX_AI_CHARS = 1600;
const MAX_TOOLS_SHOWN = 18;

function renderTurn(t, idx) {
  const out = [];
  const dur = t.end ? Math.max(1, Math.round((t.end - t.start) / 60000)) : null;
  out.push(`### 第 ${idx} 轮 · ${bj(t.start)}${dur ? `（约 ${dur} 分钟）` : ''}`);
  out.push('');

  for (const u of t.user) {
    out.push('**我（开发者）**');
    out.push('');
    out.push('```text');
    out.push(redact(u).trim());
    out.push('```');
    out.push('');
  }

  if (t.ai.length > 0) {
    let joined = t.ai.join('\n\n');
    let truncated = false;
    if (joined.length > MAX_AI_CHARS) {
      joined = joined.slice(0, MAX_AI_CHARS);
      truncated = true;
    }
    out.push('**AI 的结论与建议**');
    out.push('');
    out.push(redact(joined).trim());
    if (truncated) {
      out.push('');
      out.push(`> （此处按长度截断，该轮 AI 文本共 ${t.ai.length} 段、${t.ai.join('').length} 字；完整原文见 DSH 会话日志）`);
    }
    out.push('');
  }

  const files = [];
  for (const tool of t.tools) {
    if (FILE_TOOLS.has(tool.name) && tool.args && tool.args.file_path) files.push(toRel(tool.args.file_path));
  }
  if (files.length > 0) {
    const uniq = [...new Set(files)];
    out.push(`**本轮落盘的文件**（${uniq.length} 个）`);
    out.push('');
    for (const f of uniq.slice(0, 40)) out.push(`- \`${f}\``);
    if (uniq.length > 40) out.push(`- …… 其余 ${uniq.length - 40} 个`);
    out.push('');
  }

  if (t.tools.length > 0) {
    out.push(`**AI 的动作**（共 ${t.tools.length} 次工具调用，列出前 ${Math.min(t.tools.length, MAX_TOOLS_SHOWN)} 次）`);
    out.push('');
    for (const tool of t.tools.slice(0, MAX_TOOLS_SHOWN)) out.push(`- ${summarizeTool(tool)}`);
    if (t.tools.length > MAX_TOOLS_SHOWN) out.push(`- …… 其余 ${t.tools.length - MAX_TOOLS_SHOWN} 次（读取、检索、编译验证等）`);
    out.push('');
  }

  return out.join('\n');
}

function renderChain(chain, turns) {
  const picked = turns.filter((t) => chain.turns.includes(t.turn));
  const totalTools = picked.reduce((s, t) => s + t.tools.length, 0);
  const totalFiles = new Set(
    picked.flatMap((t) => t.tools.filter((x) => FILE_TOOLS.has(x.name) && x.args && x.args.file_path).map((x) => toRel(x.args.file_path)))
  ).size;
  const from = picked.length ? bj(picked[0].start) : '';
  const to = picked.length ? bj(picked[picked.length - 1].end || picked[picked.length - 1].start) : '';

  const lines = [];
  lines.push(`# ${chain.title}`);
  lines.push('');
  lines.push(`> 时间：${from} ~ ${to}　｜　对话轮次：${picked.length}　｜　工具调用：${totalTools} 次　｜　落盘文件：${totalFiles} 个`);
  lines.push('>');
  lines.push('> 来源：DeepSeek Harness 本地会话日志（未经改写，仅对 API Key / 邮箱 / 本机用户名打码）。时间为北京时间。');
  lines.push('');
  lines.push('## 这一段在做什么');
  lines.push('');
  lines.push(chain.intent);
  lines.push('');
  lines.push('## 值得看的地方');
  lines.push('');
  lines.push(chain.takeaway);
  lines.push('');
  lines.push('---');
  lines.push('');
  picked.forEach((t, i) => {
    lines.push(renderTurn(t, i + 1));
    lines.push('---');
    lines.push('');
  });
  return lines.join('\n');
}

/** U 阶段被省略的轮次与理由（必须公开：这是"逐字摘录"，不是"完整逐字"） */
const OMITTED_REASON = {
  51: '分数询问（评分请求）',
  68: '纯状态确认（"设好了"）',
  79: '纯审批 + 计划推进',
  95: '纯审批（"可以了，继续"）',
  97: '验收确认 + 计划推进',
  83: '分数询问与预测',
  84: '分数询问/情绪表达',
  85: '分数目标与情绪表达',
  103: '最终评分询问',
  104: '本次导出请求（元指令）',
};

function curationBlock() {
  if (!uSession) return '';
  const included = new Set();
  let first = Infinity;
  for (const c of CHAINS) {
    if (c.sessionHint !== 'uphase') continue;
    for (const n of c.turns) {
      included.add(n);
      if (n < first) first = n;
    }
  }
  // 只统计 U 阶段窗口（≥ 第一条 U 链的首轮）：更早的轮次属国赛早期阶段，
  // 已由链 05–09 覆盖，不算"省略"，否则会让人误以为丢了 66 轮实质内容。
  const all = turnsOf(uSession).filter((t) => t.user.length > 0 && t.turn >= first);
  const omitted = all.filter((t) => !included.has(t.turn));
  const earlier = turnsOf(uSession).filter((t) => t.user.length > 0 && t.turn < first).length;
  const withUser = turnsOf(uSession).filter((t) => t.user.length > 0);
  const last = withUser.length > 0 ? withUser[withUser.length - 1].turn : first;
  const byReason = new Map();
  for (const t of omitted) {
    const r = OMITTED_REASON[t.turn] || '未归类';
    if (!byReason.has(r)) byReason.set(r, []);
    byReason.get(r).push(t.turn);
  }
  const rows = [...byReason.entries()]
    .map(([r, ts]) => `| ${r} | ${ts.join('、')} | ${ts.length} |`)
    .join('\n');
  return `
## 六、收录规则（国赛续阶段：逐字摘录 + 公开筛选）

国赛续阶段窗口（第 ${first}–${last} 轮）内共 **${all.length} 轮**含开发者发言，其中：
**收录 ${all.length - omitted.length} 轮，省略 ${omitted.length} 轮**。

> 会话更早的 ${earlier} 轮属国赛早期阶段（目标校准 / 评测体系 / 首跑失败 / 复现台 / 文档重出），
> 已由链 05–09 覆盖，本表不重复统计，也不据此声称"已收录全部历史"。

**筛选原则**：只保留与产物直接相关的轮次——需求提出、方案决策、缺陷诊断、纠错迭代、验收结论。
省掉的是**不含技术信息**的往来，逐条列在下面，任何人可对照会话日志核对：

| 省略类别 | 轮次 | 条数 |
|---|---|---|
${rows}

**三条必须说清的边界**：

1. **收录的轮次是逐字的，未做改写**（含口语、含我后来推翻的判断、含被批评的记录）；
2. **被省略的轮次并未删除事实**：它们仍在 DSH 会话日志里，可用
   \`node tools/export-prompts.mjs --u-session <日志> --only u\` 重出，也可把轮次号加回 \`CHAINS\` 直接导出；
3. 因此本目录的性质是**「逐字摘录 + 公开筛选规则」**，不是「完整逐字、无一遗漏」。
   如果评审需要后者，可按命令导出全部轮次——我们不把筛选结果称作"完整"。
`;
}

function renderIndex(metas) {
  const rows = CHAINS.map((c) => {
    const stage = c.sessionHint === 'uphase'
    ? '国赛（续）'
    : (c.sessionHint === 'national' ? '国赛' : '省赛');
    const name = c.title.replace(/^[①②③④⑤⑥⑦⑧⑨]\s*/, '');
    return `| [${c.file}](${c.file}) | ${stage} | ${name} | ${c.turns.length} |`;
  }).join('\n');

  const sessionLines = metas
    .map((m) => `> - \`${m.sessionId}\`：${m.from} ~ ${m.to}，${m.turns} 轮对话、${m.tools} 次工具调用`)
    .join('\n');

  const totalTurns = metas.reduce((s, m) => s + m.turns, 0);
  const totalTools = metas.reduce((s, m) => s + m.tools, 0);

  return `# AI 对话历史 Prompt 快照

> 本目录是**真实会话记录的导出**，不是事后编写的总结。生成方式见 [tools/export-prompts.mjs](../tools/export-prompts.mjs)：
> 解析 DeepSeek Harness 的会话日志（多帧 zstd），按开发阶段切链，逐轮输出开发者原话、AI 结论与工具动作。
>
> 导出覆盖两份会话日志（省赛阶段与国赛阶段各一份）：
>
${sessionLines}
> - 合计：${totalTurns} 轮对话、${totalTools} 次工具调用、${CHAINS.length} 条链
> - 唯一改写：API Key、邮箱、本机用户名已打码

## 一、十六条链（省赛 4 条 + 国赛 5 条 + 国赛续 7 条）

| 快照 | 阶段 | 迭代 | 轮次 |
|---|---|---|---|
${rows}

> 省赛阶段的四条链记录的是"把这个项目做出来"，国赛阶段的五条链记录的是"用评测把结论钉住"：
> 目标校准 → 评测体系 → 首跑失败与三处修复 → 复现台与双仓 → 文档重出与优先级冻结。
> 国赛续的七条链记录的是"功能收尾 + 证据补强"：A–F 组落地 → S 系列冲刺 → 真机走查 →
> 运行期故障 → 界面收敛 → 证据工程 → 降级注入实测。

> **一处已知边界**：链 05–09 导出自另一份会话日志（国赛早期的独立会话，轮次编号从那 份日志算起）；
> 本份日志的 30–66 轮与它们覆盖同一阶段的不同工作，因此单独成链（09b/09c），不做轮次对照。

## 二、为什么这几条算"完整 Prompt 链"

赛道要求的完整链条 = **我的 Prompt 提问 + AI 的修改建议 + 我如何引导 AI 修 Bug**。
本目录每一条都包含三要素，且可按时间戳与会话日志逐条核对：

1. 开发者提示词**逐字保留**（含口语化、含后来被推翻的判断）；
2. AI 的结论按原文截断（截断处标注原文总字数，不代写）；
3. 每轮末尾列出 AI 实际落盘的文件与工具动作——改了什么文件、编译验证了几次，一目了然。

国赛阶段的五条链还有一个额外特征：**结论被数据推翻的过程保留在原文里**。
例如「加 AI 反而更差」「重排没有价值」这两个判断，在链内可以看到它们如何被符号检验推翻。

## 三、工具与分工

| 工具 | 用途 |
|---|---|
| **DeepSeek Harness（DSH）** | 主要 AI 编程助手：代码审计、架构方案、重构实施、编译验证、评测体系、文档撰写 |
| **阿里云百炼 · 通义千问（qwen-flash）** | 产品内置推理能力：候选菜品重排与推荐理由生成 |

本项目为**单人开发 + AI 结对**：AI 负责执行与分析，架构决策、取舍与验收由开发者确认。

## 四、与提交历史的对应

每条链都对应仓库里的若干提交（见链内"本轮落盘的文件"）。

- **国赛阶段（05–09）是逐次真实提交**：从 2026-12-04 起，每个小改动独立提交并附轮次标记，
  与链内时间戳一一对应，可用 \`git log --since=2026-12-04\` 逐条核对。
- **省赛阶段（01–04）的提交序列是按会话时间重建的**：项目进入可用状态后才建仓，
  早期轮次无法逐次留痕。重建说明见 [HISTORY.md](../HISTORY.md)。

${curationBlock()}
## 七、可复现性

- 省赛链：\`node tools/export-prompts.mjs --session <省赛会话日志> --only sec\`
- 国赛链：\`node tools/export-prompts.mjs --national-session <国赛会话日志> --only nat\`
- U 阶段链：\`node tools/export-prompts.mjs --u-session <U 阶段会话日志> --only u\`
- 完整性校验：\`node tools/export-prompts.mjs --verify\`（逐文件 sha256，证明导出后未被手改）
- 会话日志为 DSH 本地文件，不在仓库内（含运行环境信息）；如需核对，可按上述命令对同一日志重跑。
`;
}

// ---------------------------------------------------------------- 快照清单（防手改）
//
// 为什么需要清单
// --------------
// 「Prompt 快照是真实的」这句话，评委没法只靠读文件判断 —— 一份 Markdown 完全可以是
// 事后手写的。清单能证明一件具体且有限的事：**这些文件自导出后没有被改动过**。
// 它证明不了来源；来源核对需要原始会话日志（含运行环境信息，不在仓库内），
// 这一点必须在清单和 README 里写清楚，不能含糊成"已验证真实"。

const MANIFEST = 'MANIFEST.json';

function sha256(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

/** 从 README.md 里回读会话元信息，避免在清单里手写。
 *  支持两种格式：旧版单行「会话 id：… / 时间跨度：… / 规模：N 轮…」，
 *  新版列表「- `session-xxx`：时间跨度，N 轮对话、M 次工具调用」。 */
function readSessionMeta(outDir) {
  const p = path.join(outDir, 'README.md');
  if (!fs.existsSync(p)) return null;
  const text = fs.readFileSync(p, 'utf8');

  const sessions = [];
  for (const m of text.matchAll(/^[>\s]*- `(session-[0-9a-f-]+)`[：:]\s*(.+?)~\s*(.+?)，(\d+)\s*轮对话[、,]\s*(\d+)\s*次工具调用/gm)) {
    sessions.push({
      id: m[1],
      span: (m[2] + ' ~ ' + m[3]).trim(),
      turns: Number(m[4]),
      tools: Number(m[5])
    });
  }
  if (sessions.length > 0) return sessions;

  // 兜底：旧版单会话格式
  const id = text.match(/会话 id[：:]\s*`?([^`\n]+)`?/);
  const span = text.match(/时间跨度[：:]\s*([^\n（(]+)/);
  const scale = text.match(/(\d+)\s*轮对话[、,]\s*(\d+)\s*次工具调用/);
  return [{
    id: id ? id[1].trim() : null,
    span: span ? span[1].trim() : null,
    turns: scale ? Number(scale[1]) : null,
    tools: scale ? Number(scale[2]) : null
  }];
}

function buildManifest(outDir) {
  const files = fs.readdirSync(outDir)
    .filter((n) => n.endsWith('.md') || n.endsWith('.json'))
    .filter((n) => n !== MANIFEST)
    .sort();
  return {
    _note: '本清单只证明这些快照自导出后未被手改（逐文件 sha256）。它不能证明来源；' +
      '来源核对需要原始会话日志（DSH 本地文件，含运行环境信息，不在仓库内）。',
    _how: '生成：node tools/export-prompts.mjs --manifest ｜ 校验：node tools/export-prompts.mjs --verify',
    sessions: readSessionMeta(outDir),
    files: files.map((n) => {
      const text = fs.readFileSync(path.join(outDir, n), 'utf8');
      return { path: n, bytes: Buffer.byteLength(text, 'utf8'), sha256: sha256(text) };
    })
  };
}

function writeManifest(outDir) {
  const manifest = buildManifest(outDir);
  fs.writeFileSync(path.join(outDir, MANIFEST), JSON.stringify(manifest, null, 2) + '\n', 'utf8');
  return manifest;
}

function verifyManifest(outDir) {
  const p = path.join(outDir, MANIFEST);
  if (!fs.existsSync(p)) {
    console.error(`缺少 ${path.join(outDir, MANIFEST)}，先跑 --manifest`);
    return 1;
  }
  const manifest = JSON.parse(fs.readFileSync(p, 'utf8'));
  const problems = [];
  const seen = new Set();
  for (const f of manifest.files) {
    seen.add(f.path);
    const fp = path.join(outDir, f.path);
    if (!fs.existsSync(fp)) {
      problems.push(`清单里的文件不存在：${f.path}`);
      continue;
    }
    const text = fs.readFileSync(fp, 'utf8');
    if (sha256(text) !== f.sha256) problems.push(`内容与清单不一致（被手改过？）：${f.path}`);
  }
  const extra = fs.readdirSync(outDir)
    .filter((n) => (n.endsWith('.md') || n.endsWith('.json')) && n !== MANIFEST && !seen.has(n));
  for (const n of extra) problems.push(`清单外的多余文件：${n}`);

  console.log('=== Prompt 快照清单校验 ===');
  console.log(`  清单文件 ${manifest.files.length} 个，清单外 ${extra.length} 个`);
  const sessions = Array.isArray(manifest.sessions) ? manifest.sessions : [];
  for (const s of sessions) {
    console.log(`  会话 ${s.id || '?'} ｜ ${s.span || '?'} ｜ ` +
      `${s.turns ?? '?'} 轮 / ${s.tools ?? '?'} 次工具调用`);
  }
  if (problems.length === 0) {
    console.log('  ✅ 全部一致：快照自导出后未被改动。');
    console.log('  说明：本校验只覆盖"未被手改"，不覆盖来源真实性（来源需原始会话日志）。');
    return 0;
  }
  for (const p2 of problems) console.log(`  ❌ ${p2}`);
  return 1;
}

// ---------------------------------------------------------------- main

const argv = process.argv.slice(2);
const argOf = (name) => {
  const i = argv.indexOf(name);
  return i >= 0 ? argv[i + 1] : undefined;
};

const sessionPath = argOf('--session');
const nationalSession = argOf('--national-session');
const uSession = argOf('--u-session');
const only = argOf('--only'); // sec | nat | u | 空（全部）
const outDir = argOf('--out') || 'AI-PROMPTS';

// --manifest / --verify 不需要会话日志：这两个模式只处理"仓库里已有的快照文件"
if (argv.includes('--verify')) {
  process.exit(verifyManifest(outDir));
}
if (argv.includes('--manifest')) {
  const m = writeManifest(outDir);
  console.log(`已写出 ${path.join(outDir, MANIFEST)}：${m.files.length} 个文件`);
  process.exit(0);
}

if (!sessionPath && !nationalSession && !uSession) {
  console.error('用法: node tools/export-prompts.mjs --session <省赛会话日志> [--national-session <国赛会话日志>] [--out AI-PROMPTS]');
  console.error('     可选 --only sec|nat|u：只重出某个阶段的链（其余阶段的文件保持不动）');
  console.error('      node tools/export-prompts.mjs --manifest   生成快照清单（不需要会话日志）');
  console.error('      node tools/export-prompts.mjs --verify     校验快照是否被手改');
  process.exit(1);
}

// 会话 id 从目录名推断（session-xxxx / uuid）
function sessionMetaOf(turns, file) {
  const base = path.basename(path.dirname(file));
  const sessionId = base.startsWith('session-') || /^[0-9a-f-]{36}$/.test(base) ? base : path.basename(file);
  return {
    sessionId,
    from: bj(turns[0].start),
    to: bj(turns[turns.length - 1].end || turns[turns.length - 1].start),
    turns: turns.filter((t) => t.user.length > 0).length,
    tools: turns.reduce((s, t) => s + t.tools.length, 0),
  };
}

const cache = new Map();
function turnsOf(file) {
  if (!cache.has(file)) cache.set(file, readTurns(file));
  return cache.get(file);
}

// 选择要重出的链：--only sec|nat 用于分阶段重出（另一阶段的文件保持不动）
const wanted = CHAINS.filter((c) => {
  if (!only) return true;
  if (only === 'u') return c.sessionHint === 'uphase';
  if (only === 'nat') return c.sessionHint === 'national';
  // sec：既不是 national 也不是 uphase
  return c.sessionHint !== 'national' && c.sessionHint !== 'uphase';
});
const runnable = [];
for (const c of wanted) {
  const file = c.sessionHint === 'uphase' ? uSession
    : (c.sessionHint === 'national' ? nationalSession : sessionPath);
  if (!file) {
    console.log(`  跳过 ${c.file}（未提供对应阶段的会话日志）`);
    continue;
  }
  const turns = turnsOf(file);
  if (turns.some((t) => chain_has(c, t))) runnable.push({ chain: c, turns });
}

function chain_has(c, t) {
  return c.turns.includes(t.turn);
}

if (runnable.length === 0) {
  console.error('没有任何链可重出：请检查 --session / --national-session 与 --only 的组合');
  process.exit(1);
}

fs.mkdirSync(outDir, { recursive: true });
for (const item of runnable) {
  const p = path.join(outDir, item.chain.file);
  fs.writeFileSync(p, renderChain(item.chain, item.turns), 'utf8');
  const size = fs.statSync(p).size;
  console.log(`  写出 ${p}  ${(size / 1024).toFixed(1)} KB`);
}

// 索引与清单按"当前目录里真实存在的链文件"重建，保证与磁盘一致
const metas = [];
if (sessionPath) metas.push(sessionMetaOf(turnsOf(sessionPath), sessionPath));
if (nationalSession) metas.push(sessionMetaOf(turnsOf(nationalSession), nationalSession));
if (uSession) metas.push(sessionMetaOf(turnsOf(uSession), uSession));
fs.writeFileSync(path.join(outDir, 'README.md'), renderIndex(metas), 'utf8');
console.log(`  写出 ${path.join(outDir, 'README.md')}`);
const manifest = writeManifest(outDir);
console.log(`  写出 ${path.join(outDir, MANIFEST)}（${manifest.files.length} 个文件，供 --verify 校验是否被手改）`);
