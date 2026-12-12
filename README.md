# 懂吃 DongChi · 把"今天吃什么"和"这顿花多少钱"一次决定
> **评委先看这一页**：[index.html](index.html) —— 60 秒入口，把 demo / 评测图 / 技术文档 / 截图 / 两个仓库聚在一屏，零外部依赖，双击可开。


[![verify](https://github.com/s1316339343/DongChi_V2.event_czb/actions/workflows/verify.yml/badge.svg)](https://github.com/s1316339343/DongChi_V2.event_czb/actions/workflows/verify.yml)
[![Gitee](https://img.shields.io/badge/Gitee-%E5%9B%BD%E5%86%85%E9%95%9C%E5%83%8F-c71d23)](https://gitee.com/yunduanss/dong-chi_-v2)

> 第九届传智杯全国大学生数智创新与AI应用大赛 · **AI 创新应用挑战赛（个人赛）** 参赛作品
> 平台：HarmonyOS 6.0.2（API 22）｜语言：ArkTS / ArkUI
>
> 代码仓库：GitHub <https://github.com/s1316339343/DongChi_V2.event_czb>　｜　**Gitee 镜像（国内直连）** <https://gitee.com/yunduanss/dong-chi_-v2>
> 许可证：MIT

## 评委 60 秒路径

> 本作品是**鸿蒙原生 App**，但评委不必安装 DevEco Studio、也不必持有鸿蒙设备就能验证核心逻辑。

**方式 1 · 最快（1 分钟，零安装）**
下载 [`demo-offline.html`](https://gitee.com/yunduanss/dong-chi_-v2/releases/download/v2.0.0/demo-offline.html)（Gitee 直链）后双击打开，或直接双击仓库里的 [`demo/index.html`](demo/index.html) —— 一个自包含的单文件页面（222 KB），
用同一套检索 / 提示词 / 闸门逻辑在浏览器里跑完整条决策链路：
`本地检索 → 12 个候选（含被排除原因）→ 提示词原文 → 模型返回 → 四道闸门逐条判定 → 断网降级`。
首屏有明确的定位声明（App 是主交付物，本页是同一套规则的复刻），不是替代品。

<!-- 部署到 Vercel / Cloudflare Pages / Gitee Pages 后，把在线链接补在下面这一行，评委可直接点开 -->
<!-- 在线版：https://<your-deployment> -->

**方式 2 · 有鸿蒙设备（5 分钟）** 下载 [HAP](https://gitee.com/yunduanss/dong-chi_-v2/releases/download/v2.0.0/entry-default-signed.hap) → `hdc install entry-default-signed.hap` → 走一遍三问决策。
**方式 3 · 有 DevEco（10 分钟）** 源码编译，见 [4.2](#42-路径-b从源码编译约-8-分钟)。
**方式 4 · 有 Node（2 分钟）** 复核评测结论与 gold set，见 [4.3](#43-路径-c跑测试约-5-分钟) 与 [`tools/eval/`](tools/eval/)。

### 视觉资源（代码生成，非网图）

App 图标、启动图标与首页三个功能图标都由 `tools/make-icons.py` **用代码绘制**（Pillow，4× 超采样），
不含任何外部素材，也没有版权风险：

```bash
python tools/make-icons.py     # 重新生成 background / foreground / startIcon / ic_qa / ic_compare / ic_search
```

- 主图标：圆角方形主色渐变 + 白色碗筷与热气（原来是直角橙方块，无透明通道）；
- 功能图标：对话气泡（三问）/ 天平（自己做 vs 外卖）/ 放大镜（一键去搜），替换原 emoji。

**仍存的视觉局限**：499 道菜的配图仍是 emoji（菜品数据自带），没有专业视觉设计参与；
这是如实写下的短板，不靠"设计感"撑评分。

## 零依赖复现（不需要账号 / 设备）

原先"可复现"要求一台鸿蒙设备 + 一个百炼账号 + 有效额度，评委做不到，只能靠信任。
现在有一条零依赖通路：

```bash
node tools/replay/replay.mjs      # 离线回放全部夹具，生成报告
```

打开 `tools/replay/replay-report.html` 即可看到一次**真实模型调用**的完整链路：
本地检索候选 → 模型原始输出（夹具内原始文本） → 闸门判定 → 最终三道菜与理由。

诚实边界：这是**回放**，不是实时调用。检索层用当前代码重新计算并与夹具逐项比对，
不一致会直接报红（自检第 12 项门禁会跑它）。它证明"给定该次模型输出，链路可确定性重演"，
不证明"模型每次都这么答"。

重新抓取夹具（需要 Key，仅此一步需要）：`node tools/replay/capture.mjs --scenario S07`

检索层上限实验（**不需要 Key**）：`node tools/candidate-experiment.mjs`；结论见 `docs/research/retrieval-ceiling.md`（覆盖率上限 0.283，目标 0.35 不成立）。

提示词 A/B 对照（需要 Key）：`node tools/eval/ab.mjs --only v1,v3`；结论与局限见 `docs/research/prompt-ab.md`。

## 复现矩阵：不同身份的评委能验证什么

| 评委手里有什么 | 能验证到哪一步 | 走哪条路 | 耗时 |
|---|---|---|---|
| 只有浏览器 | 决策链路是否按文档描述的方式工作（检索 / 提示词 / 闸门 / 降级） | **方式 1：下载 `demo-offline.html` 双击打开** | 1 分钟 |
| 有鸿蒙设备 | 真机界面、动效、冰箱与购物清单闭环 | 方式 2：装 HAP（见 4.1） | 5 分钟 |
| 有 DevEco Studio | 自己编译、跑单测、看代码 | 方式 3：源码编译（见 4.2） | 10 分钟 |
| 有 Node.js | 复核 60 场景评测（40 条含人工 gold）、gold set 校验、显著性检验 | 方式 4：`node tools/eval/...`（见 4.3） | 2 分钟 |

> **三条路径之外还有一件事可以核**：本项目的评测结论（含"AI 到底有没有用"的 2×2 对照与 p 值）
> 全部归档在 [`tools/eval/results/`](tools/eval/results/)，都是纯文本，不需要复跑消耗 API 额度。

> **其它材料入口**
> ① 界面截图 → [界面一览](#界面一览)
> ② 过程真实性与演进链路 → [HISTORY.md](HISTORY.md)
> ③ 与 AI 的完整对话（逐轮原文） → [AI-PROMPTS/](AI-PROMPTS/README.md)
> ④ 设计与取舍 → [技术文档.md](技术文档.md)

---

## 一、项目简介

"今天吃什么"是每天要面对 3 次的高频决策，真正的难点不在"不知道有哪些菜"，而在于**约束条件下的取舍**：时间够不够、预算够不够、冰箱里还有什么、有没有忌口、**自己做还是点外卖更划算**。

懂吃是一套**决策系统**而非推荐工具：

```
三问渐进式收敛条件  →  AI 在合规候选内重排并解释  →  自己做 vs 外卖对比
                                                          ↓
                                            冰箱食材管理 + 购物清单闭环
```

### 核心差异化：把"吃什么"延伸到"怎么吃更划算"

多数推荐类应用只回答"吃什么"。懂吃对每道推荐菜同时给出：

| | 自己做 | 点外卖 |
|---|---|---|
| 耗时 | 烹饪时间 | 配送时间 |
| 花费 | 食材成本 | 外卖价格 |
| 食材 | **家里是否已有**（精确到缺哪几样） | 无需动手 |

并据此给出判断，例如："你家里已有大部分食材，只需补买紫菜就能做！"

---

## 二、AI 能力设计（核心）

### 2.1 设计原则

> **硬约束由确定性代码保证，生成式模型只负责它真正擅长的语义理解与解释。**

### 2.2 为什么不能"直接把条件丢给大模型"

早期实现是**一次裸调用**：把用户条件拼成 prompt，让模型直接输出 3 道菜的 JSON。实测暴露三类问题：

1. **幻觉** —— 模型推荐菜品库里不存在的菜，下游无法展示详情、无法算成本
2. **约束违反** —— 即使 prompt 写了"不吃辣"，仍可能推荐麻辣香锅
3. **事实失真** —— 模型自己编造价格与耗时，与本地数据不一致

**根因**：把「约束求解」和「语义理解」两类完全不同的任务交给了同一个组件。

### 2.3 三段式管道

```
┌─────────────────────────────────────────────────────────┐
│ ① 本地结构化检索（确定性）                                │
│   · 忌口一票否决（不吃辣/不吃香菜/不吃海鲜/素食）          │
│   · 预算硬过滤                                            │
│   · 多维加权评分（分类/时间/预算/食材匹配度）              │
│   499 道菜 ──▶ 约 12 个必然合规的候选                      │
└───────────────────────┬─────────────────────────────────┘
                        │
┌───────────────────────▼─────────────────────────────────┐
│ ② 云端 LLM 重排（语义）                                   │
│   · 只在候选集合内排序 → 从架构上杜绝幻觉                 │
│   · 结合"两个人吃""今天不想动手"等软信息生成个性化理由     │
└───────────────────────┬─────────────────────────────────┘
                        │
┌───────────────────────▼─────────────────────────────────┐
│ ③ 结构化校验（防幻觉闸门）                                │
│   · 候选白名单校验菜名    · 二次忌口校验                   │
│   · 分数夹取 0~100        · 理由截断与兜底                 │
└───────────────────────┬─────────────────────────────────┘
                 失败 ↙          ↘ 成功
        ┌──────────────┐   ┌──────────────────────┐
        │ ④ 本地降级    │   │ 数值与语义分离后合并   │
        │  模板理由     │   │ 时间/成本取自本地数据  │
        └──────────────┘   └──────────────────────┘
```

**关键设计：数值与语义分离。**
模型只决定排序与理由，所有时间 / 成本 / 食材是否齐备**一律取自本地数据**（`mergeRerankWithLocal`）。即使模型对价格判断有偏差，也不会污染用户看到的事实信息。

### 2.4 降级路径（异常处理）

| 触发条件 | 行为 |
|---|---|
| 未配置 API Key | 纯本地推荐，设置页提示填写 |
| 用户在设置中关闭 AI | 纯本地推荐 |
| 网络异常 / 超时 | 回退本地排序并说明原因 |
| 免费额度用尽（HTTP 403） | 回退本地排序，错误翻译为可懂文案 |
| 模型输出无法解析 | 自动重试一次（降温至 0.1），仍失败则回退 |
| 校验后无有效结果 | 回退本地排序 |

**降级不是补丁而是设计的一部分**：本地引擎本身就是完整可用的推荐器，云端 AI 提供的是"更贴合的排序与解释"这一增量价值。

---

## 三、功能清单

| 模块 | 说明 |
|---|---|
| 三问决策 | 口味方向 → 时间/预算/忌口 → 家中食材，逐步收敛 |
| AI 推荐 | 候选重排 + 个性化理由；支持"补充说明"输入软信息 |
| 自己做 vs 外卖 | 成本与时间对比，标注缺哪些食材 |
| 冰箱管理 | 多冰箱、七大分类、一键全选、自定义食材 |
| 购物清单 | 多菜食材合并去重、自动过滤家中已有、用量估算、导出 |
| 菜品详情 | 步骤与营养（已标注"通用做法 / 仅供参考"） |
| 收藏 / 决策记录 | 收藏反馈进推荐；记录可复现当时的决策 |
| 饮食仪表盘 | 口味分布、预算分布、时间偏好、消费趋势 |
| 语音播报 | TTS 播报推荐结果 |

### 界面一览

<table>
  <tr>
    <td width="33%" align="center"><img src="docs/screenshots/01-首页.png" width="230"><br><sub><b>① 首页</b>　一句话定位 + 三个入口</sub></td>
    <td width="33%" align="center"><img src="docs/screenshots/02-第二问.png" width="230"><br><sub><b>② 第二问 · 限制条件</b>　已预填默认值，可直接下一步</sub></td>
    <td width="33%" align="center"><img src="docs/screenshots/03-第三问.png" width="230"><br><sub><b>③ 第三问 · 冰箱食材</b>　七大分类，支持搜索与自定义</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/04-推荐结果-加载中.png" width="230"><br><sub><b>④ AI 决策过程</b>　三阶段进度 + 模型逐字输出</sub></td>
    <td align="center"><img src="docs/screenshots/05-推荐结果-已完成.png" width="230"><br><sub><b>⑤ 推荐结果</b>　工具调用轨迹 + 自己做 vs 外卖</sub></td>
    <td align="center"><img src="docs/screenshots/06-推荐结果-展开漏斗.png" width="230"><br><sub><b>⑥ 为什么是这 3 道</b>　499 → 12 → 3 的可解释漏斗</sub></td>
  </tr>
</table>

> 第 ④ 张是评审标准里点名的"AI 响应状态提示"：左边三阶段（✅ 本地检索 → ⏳ 云端重排 → ○ 结构校验），
> 右边是模型正在逐字生成的原始输出。降级时只把出问题的那一步标成 ⚠️，不会假装全部成功。

---

## 四、10 分钟极速复现

> 三条路径，按目的选一条即可：
> **A → 只想看效果**（1 分钟，不装 IDE）｜**B → 想自己编译**（约 8 分钟）｜**C → 想跑测试**（约 5 分钟）

### 4.0 依赖清单（先看这个，决定你要不要装 IDE）

| 类别 | 依赖 | 版本 | 说明 |
|---|---|---|---|
| 运行时 | **无第三方运行时依赖** | — | `entry/oh-package.json5` 的 `dependencies` 为空，全部逻辑基于 ArkTS 标准库与 HarmonyOS Kit |
| 测试 | `@ohos/hypium` | 1.0.25 | 官方单测框架（devDependency） |
| 测试 | `@ohos/hamock` | 1.0.0 | 官方 mock 框架（devDependency） |
| 构建 | DevEco Studio | ≥ 6.1.1.280 | 提供 SDK / hvigor / JBR |
| 构建 | HarmonyOS SDK | 6.0.2（**API 22**） | 见 [build-profile.json5](build-profile.json5) 的 `compileSdkVersion` |
| 构建 | hvigor | 6.24.2 | 随 DevEco 附带 |
| 构建 | Node.js | 24.x | 随 DevEco 附带（`tools\node`） |
| 构建 | JDK | 21（DevEco 自带 JBR） | 打包步骤要求 `java` 在 PATH 中 |
| 数据 | 菜品库 / 详情库 | — | 499 道，随源码内置，**无需下载** |
| 可选 | 阿里云百炼 API Key | — | 不配置也能全功能使用（自动降级本地引擎） |

> **为什么没有 `package.json` / `npm install`**：这是纯 ArkTS 工程，不是 Web 前端。
> 依赖由 DevEco 的 SDK 与 ohpm 管理，`oh_modules/` 已在 `.gitignore` 中。

### 4.1 路径 A：直接体验（1 分钟）

**A1 · 零安装（推荐，不需要鸿蒙设备）**

下载 **[demo-offline.html](https://gitee.com/yunduanss/dong-chi_-v2/releases/download/v2.0.0/demo-offline.html)**（Gitee 直链，国内可访问，222 KB）→ **双击用浏览器打开**。
这是一个自包含的单文件页面，用同一套检索 / 提示词 / 闸门逻辑跑完整条决策链路，
详细说明见[评委 60 秒路径](#评委-60-秒路径)。

**A2 · 装到鸿蒙设备（需要 API 22+ 设备或模拟器）**

1. 从发行版下载 **[entry-default-signed.hap](https://gitee.com/yunduanss/dong-chi_-v2/releases/download/v2.0.0/entry-default-signed.hap)**（release 签名包，0.68 MB）；
2. `hdc install entry-default-signed.hap`（或把包拖进设备窗口）；
3. 打开「懂吃」，走一遍三问决策。

> **签名已验**：包内签名块版本 3、profile 类型 release，用官方 `hap-sign-tool verify-app` 验签通过
> （证书链 `CN=Huawei CBG Root CA G2`）。
>
> ✅ **已决定（U13）：国赛提交包统一使用 `com.example.dongchi`**（签名证书与该包名绑定）。
> 源码 `AppScope/app.json5` 默认仍是 `cn.dongchi.app`；打提交包时用
> `node scripts/build-signed.mjs --buildMode release --bundle com.example.dongchi`。
> 历史备注：
> 而源码里的 `bundleName` 是 `cn.dongchi.app`。原因是 `.p7b` 描述文件与 bundleName 绑定，
> 现有签名材料是早期用 `com.example.dongchi` 生成的；重新生成 profile 需要华为账号 / AGC。
> **两者界面与功能完全一致，只有包标识不同**，详见技术文档「已知局限」。
>
> 仓库按设计不含任何签名口令（本项目早期曾因此整改并重写历史），所以包只从发行版分发。

### 4.2 路径 B：从源码编译（约 8 分钟）

前置：安装 DevEco Studio 6.1.1.280+（含 HarmonyOS SDK API 22）。

```bash
# 国内网络建议用 Gitee 镜像（GitHub 克隆可能超时）
git clone https://gitee.com/yunduanss/dong-chi_-v2.git
# 或：git clone https://github.com/s1316339343/DongChi_V2.event_czb.git
cd DongChi_V2.event_czb
```

**① 设置环境变量**（模板见 [env.example.ps1](env.example.ps1) / [env.example.bat](env.example.bat)，只填路径、不含密钥）

```powershell
Copy-Item env.example.ps1 env.local.ps1   # 把里面的 DevEcoRoot 改成自己的安装位置
. .\env.local.ps1                          # 打印三个路径并自检是否存在
```

**② 编译**

```powershell
& $env:HVIGOR_BAT assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`
（仓库不含签名口令，因此只产出 unsigned 包，属预期行为；要签名包见 4.5）

**③ 运行**：DevEco Studio 打开项目 → 等同步完成 → 连设备或启动模拟器 → 点 Run。

**④ 本机实测基线**：编译 19–28 秒，输出 `BUILD SUCCESSFUL`，**0 error**；
代码级告警已清零，仅剩两处**环境/工具层面**的提示（详见下方"告警口径"）。

### 4.3 路径 C：跑测试（约 5 分钟）

分两层，**都不依赖网络**：

**① 本地单测（88 个用例，不需要真机）** —— `entry/src/test/*.test.ets`
覆盖菜品数据完整性：499 道菜 ⇄ 499 条详情一一对应、每道菜步骤结构正确、
营养字段齐全、标签常量长度、食材分类不重复。

**② 设备侧测试（11 个用例，需真机或模拟器）** —— `entry/src/ohosTest/ets/test/AiPipelineTest.test.ets`

```powershell
& $env:HVIGOR_BAT assembleHap --mode module -p module=entry@ohosTest -p product=default
# 然后用 DevEco Studio 的 Test 运行器执行
```

覆盖：防幻觉（候选外菜名丢弃）、忌口拦截、数量截断、分数夹取、理由截断与兜底、
非 JSON 判定、重复菜名去重、markdown 围栏提取、嵌套 JSON、字符串内花括号。

**③ 仓库自检（不需要 DevEco，CI 也跑这个）**

```powershell
node scripts/verify.mjs
```
检查 9 项：无构建产物/签名材料/本地密钥入库、所有 JSON 配置可解析、菜品数据一致（499 ⇄ 499）、
源码无 `console.*` 残留、源码无明文 Key、**文档数字与代码一致**（用例数、菜品数）、
**Prompt 快照与 MANIFEST.json 哈希一致**（导出后未被手改）、**复现台与菜品库同步**（防止 demo 过期）。

后三项是新加的门禁，各自都能真的失败（已实测）：
改一个字符的快照 → "被手改过"；把 499 写成 498 → "文档数字与代码不一致"；
改了菜品库却没重跑 `build-demo.mjs` → "复现台已过期"。

### 4.4 配置云端 AI（可选）

不配置时 App **全功能可用**，仅推荐理由退化为模板文案。

```text
App 内填写（唯一方式）：
我的 → AI 能力设置 → 填入 API Key → 保存
```

**获取 API Key**：登录 [阿里云百炼控制台](https://bailian.console.aliyun.com/settings/api-key) 创建。
新用户每个模型约有 100 万 Token 免费额度，有效期 90 天。**默认模型为 `qwen-plus`**（2026-12-10 起）：`qwen-flash` 更便宜，但免费额度用尽后账号会进入「仅使用免费额度」模式并返回 `403 AllocationQuota.FreeTierOnly`，需在控制台关闭该开关或充值后才能调用；设置页可自行覆写模型名。

> **安全说明（重要）**：密钥保存到**系统密钥库（Asset Store，硬件级加密）**，不再明文写入 Preferences；
> 老版本升级时会在启动阶段自动迁移（先写密钥库、成功后再删明文）。发布包内不携带任何凭据。
> 本项目曾支持从 `rawfile/ai-config.local.json` 预置密钥，该机制已移除 ——
> rawfile 会被完整打包进 HAP，`.gitignore` 只能挡住版本库、挡不住安装包，
> 任何拿到 HAP 的人都能解包取出其中的 Key。
> 源码与提交历史中均不含明文密钥（可用 `git log -S "sk-" --oneline` 自查）。
> 生产环境建议改为服务端代理：把 `baseUrl` 指向自建接口即可，检索/重排/校验逻辑无需改动。

### 4.5 构建签名包（需要直装时才做）

仓库中的 `build-profile.json5` **不含任何签名口令**（`signingConfigs` 为空），
因此克隆后可直接编译出**未签名**包；要产出自用的**已签名**包，二选一：

**方式一：脚本注入（推荐，构建后自动还原配置）**

```bash
# 1) 准备本地私有签名配置（该文件已被 .gitignore 忽略）
cp signing/signing-config.example.json signing/signing-config.local.json
# 编辑 signing-config.local.json，填入你自己的证书路径与口令

# 2) 设置 hvigor 路径并构建
set HVIGOR_BAT=<DevEco Studio>\tools\hvigor\bin\hvigorw.bat
node scripts/build-signed.mjs
# 可选：node scripts/build-signed.mjs --buildMode release
```

脚本流程：读取本地签名 → 临时注入 `build-profile.json5` → 执行 hvigor →
**无论成功失败都还原配置**（并在下次启动时检测上次异常残留）。

**方式二：DevEco Studio 内配置**

`File > Project Structure > Signing Configs` 勾选自动生成或手动填写，
IDE 会在本地补全 `signingConfigs`（此改动仅存在于你的工作区，不应提交）。

> **安全说明**：签名口令只存在于 `signing/signing-config.local.json`（已 gitignore）。
> 证书文件（`.p12` / `.p7b` / `.cer`）同样不入库。

### 4.6 常见问题（复现时最容易卡住的四处）

| 现象 | 原因与处理 |
|---|---|
| `spawn java ENOENT` | 打包步骤要求 `java` 在 PATH 中：先 `. .\env.local.ps1`（或 `env.local.bat`） |
| `SDK not found` / 报 SDK 版本不符 | `DEVECO_SDK_HOME` 要指向 `...\DevEco Studio\sdk`，且 SDK 需含 API 22 |
| 编译成功但没有 signed 包 | **属预期**：仓库不含签名口令，见 4.5 |
| App 里 AI 总是走本地推荐 | ① 未配 Key；② 设置页里的 Key 已失效或额度用尽（HTTP 401/403）。换 Key 请在「我的 → AI 能力设置」里粘贴保存 |

---

## 五、项目结构

```
entry/src/main/ets/
├── pages/                  15 个页面
│   ├── Index.ets           首页
│   ├── StepOne/Two/Three   三问决策
│   ├── Recommend.ets       推荐结果（含补充说明输入）
│   ├── DishDetail.ets      菜品详情
│   ├── FridgePage.ets      冰箱列表
│   ├── FridgeEditPage.ets  冰箱编辑
│   ├── ShoppingList.ets    购物清单
│   ├── Favorites.ets       收藏
│   ├── DecisionRecords.ets 决策记录
│   ├── DietDashboard.ets   饮食仪表盘
│   ├── AiSettings.ets      AI 能力设置
│   └── Profile/ProfileDetail
├── model/                  纯数据模型（不依赖 UI）
│   └── DishModel.ets       Dish 展示模型 + 路由/JSON 序列化结构
├── service/                服务层
│   ├── CloudAiService.ets  ★ AI 能力层（重排/校验/降级/密钥）
│   ├── RecommendService.ets★ 决策编排（三段式管道）
│   ├── DbService.ets       relationalStore 数据访问
│   ├── DishTypes.ets       类型与共享常量
│   ├── LocalDishes.ets     499 道菜品库（4 个分片）
│   ├── DishDetailData.ets  499 道步骤与营养（方法池 + 索引表）
│   ├── IngredientCategories.ets 食材分类共享常量
│   ├── TtsService.ets      语音播报（用户手动触发）
│   ├── Logger.ets          统一日志出口（hilog，release 不被裁剪）
│   ├── UiAction.ets        轻提示统一出口（集中异常兜底）
│   └── FridgeState.ets     页面间状态传递
└── resources/              资源（base / dark 两套主题色，无预置凭据）

entry/src/ohosTest/ets/test/  设备侧测试
├── AiPipelineTest.test.ets AI 链路单元测试（11 个用例）
└── List.test.ets           测试聚合入口

entry/src/test/               本地单测（无需真机）
├── *.test.ets              数据完整性 / 约束 / 管道 / 工具 / 工具闸门 / 偏好信号 / 对抗（88 个用例）
└── List.test.ets           测试聚合入口

scripts/verify.mjs            仓库自检（CI 门禁，见 .github/workflows/ci.yml）
```

---

## 六、技术要点

### 性能
- 推荐引擎克隆次数由约 500 次降至 3 次（只克隆最终选中项）
- 打分权重移出 500 次循环，循环内只做增量计算
- 决策记录渲染不再每帧 `JSON.parse`
- 购物清单图标表与用量规则提升为模块常量
- 详情数据由「499×5 行逐条步骤」压缩为「8 套方法池 + 7 组营养池 + 每菜一行索引」，
  文件 4994 行 → 618 行（**-88%**），组装在模块加载时完成一次，调用方无感知

### 正确性
- 忌口双重校验：本地字段过滤 + 云端返回后菜名二次扫描
- 演示兜底数据不写入决策记录，避免污染统计
- 同一决策内的"换一批"不重复写库
- 偏好画像缓存于决策新增 / 删除 / 收藏变化时失效
- **食材齐备判定在云端/本地两条路径上走同一规则**（此前本地路径完全不计算，
  导致"家里食材齐全"永远显示成"需要购买食材"）
- 降级弹窗只在「本地引擎也失败、退回内置兜底菜」时出现，不再误报

### 健壮性
- JSON 提取采用**括号配对扫描**（非贪婪正则），可穿透 markdown 围栏与解释文字，并正确跳过字符串内花括号
- TTS 监听器按 `requestId` 校验归属，丢弃过期回调
- TTS 初始化使用 in-flight Promise，防止并发初始化泄漏引擎
- DB 访问统一 `try/finally` 释放 ResultSet，`close()` 失败不会覆盖真实业务异常
- 页面跳转 / 轻提示集中兜底，跳转失败只记日志，不产生无上下文的崩溃
- **编译 0 error**（debug / release / ohosTest 三目标均验证）；告警口径见下：

  **告警口径（不写"0 warning"是因为它不是真的）**：
  一次 **clean build** 后剩两处提示，都不是代码问题——
  ① `No signingConfig found for product default`：仓库刻意不含证书与口令（见 4.3），
     本地产签名包用 `scripts/build-signed.mjs` 注入后即消失；
  ② `'start_window_background' conflict`：只在 ohosTest 目标出现，
     起因是浅色与深色各自声明了启动背景色（`base` #FFFFFF / `dark` #000000），
     属于构建工具在测试目标合并资源时的提示；删掉深色声明会让深色模式启动页变白，不值得。
  代码级 ArkTS 告警（`Function may throw exceptions`，共 29 条）已在 E8 中全部修掉。

---

## 七、凭据与安全

本仓库**不包含任何签名口令、证书文件或 API Key**，具体处置如下：

| 凭据 | 存放位置 | 是否入库 |
|---|---|---|
| 签名口令 | `signing/signing-config.local.json` | ❌ 已 gitignore |
| 签名证书 `.p12/.p7b/.cer` | 项目外（本地路径由上面文件指向） | ❌ 已 gitignore |
| 百炼 API Key | 系统密钥库 Asset Store（用户在 App 内填写；老的明文值启动时自动迁移） | ❌ 不随包分发 |
| 签名配置模板 | `signing/signing-config.example.json` | ✅ 可入库 |

> **为什么不再有 rawfile 密钥模板**：`rawfile/` 会被完整打包进 HAP，
> 预置密钥等于把凭据随安装包公开分发。该机制已整体移除，发布包内不含任何凭据。

> **关于历史版本**：早期提交曾把签名口令写在 `build-profile.json5` 中，
> 已通过重写历史彻底移除，并对全部提交校验过不含口令。
> 若你曾使用过该密钥库，**建议轮换签名口令并重新生成证书**。

---

## 八、文档索引

| 文档 | 内容 |
|---|---|
| [技术文档.md](技术文档.md) | 架构设计、AI 原理、意图控制策略、测试方案、**评测实证（第九章：三次失败与三次纠正，含配对检验与 p 值）**、已知局限（**唯一源文件**，PDF/DOCX 由 `tools/build-doc.py` 生成，不入库） |
| [AI-PROMPTS/](AI-PROMPTS/README.md) | **AI 对话原始记录**：**9 条完整 Prompt 链**（省赛 4 条 + 国赛 5 条，47 轮对话、925 次工具调用；逐轮原文 + 落盘文件 + 工具动作） |
| [AI-PROMPTS.md](AI-PROMPTS.md) | 上述记录的导读：工具分工、关键对话清单、返工记录 |
| [HISTORY.md](HISTORY.md) | 提交历史重建说明（为什么重建、改了什么、如何核对与回滚） |
| [docs/eval-matrix-16x9.png](docs/eval-matrix-16x9.png) | **评测结果一页图（16:9）**：三方案对照 + 四个配对检验 + 三个关键数字；视频素材，由 `tools/build-eval-poster.py` 生成 |
| [docs/申报书-评分对照.md](docs/申报书-评分对照.md) | **申报书对照表（S12）**：官方五维评分表逐格映射到证据文件、PDF 页码与可跑命令；含自评与待补项 |
| [docs/video-script.md](docs/video-script.md) | **视频脚本（S11）**：7 分钟分镜 + 逐字口播 + 提词卡；AI 协同段 3 分 15 秒，主线是"我怎么抓出 AI 的错误" |
| [docs/architecture.md](docs/architecture.md) | **三层能力架构图**（确定性约束层 / 生成式语义层 / 校验闸门 + 6 条降级链），含 Mermaid 与纯文本两版 |
| [docs/research/](docs/research/) | **需求与竞品证据**：问卷与任务测试物料、成本量化（可一条命令重算）、四维竞品对比 |
| [应用介绍.md](应用介绍.md) | 面向用户的功能与场景介绍 |

---

## 九、已知局限

| 局限 | 说明 |
|---|---|
| 营养数据为区间估算 | 按菜系粗分，页面已标注"仅供参考" |
| 步骤为通用做法 | 8 套方法池组合，页面已标注"通用做法" |
| 客户端持有密钥 | Key 存系统密钥库（Asset Store），发布包内不含预置凭据；但客户端持有密钥本身仍有风险，生产建议改服务端代理 |
| 未做 Navigation 重构 | 已把 `@ohos.router` 模块级调用全部迁到 `UIContext.getRouter()`（非废弃接口）。进一步改成 `Navigation` + `NavPathStack` 属于导航架构重写，需真机回归，本机无设备故未做 |
| 暗色主题只覆盖调色板 | `dark/element/color.json` 已补全 21 个语义色，token 化的组件会跟随系统深色；但画布图表配色是数据可视化色板，不随主题变化 |
| 长列表虚拟化未覆盖全部 | 收藏页与记录页已改 `List`+`LazyForEach`（配 `BasicDataSource` 数据源）；冰箱页仍是 `Scroll`+`ForEach`（复合栏结构，待设备回归后再改） |
| 顶部返回栏：**曾是统一组件，现已回退为内联** | 抽出来的 `PageHeader` 组件在真机上**渲染成空**（8 页失去可见返回入口，编译与 11 项自检均未发现），已删除组件、改为**每页内联头部**（9 页）。教训写在 `docs/research/s1-walkthrough.md`：**门禁证明不了"显示出来"** |

详见 [技术文档.md](技术文档.md) 第六章。
---

## 十、开源许可

本项目以 [MIT License](LICENSE) 开源，可自由用于学习、教学与二次开发。

欢迎提交 Issue 反馈问题；若用于竞赛或其他公开场合，请注明来源。

### 致谢

- [HarmonyOS](https://developer.huawei.com/) 提供开发框架与工具链
- [阿里云百炼](https://bailian.console.aliyun.com/) 提供大模型推理能力（通义千问）
