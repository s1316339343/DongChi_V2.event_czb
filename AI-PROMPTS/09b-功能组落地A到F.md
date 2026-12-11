# ⑨b 功能组落地：A/B/C/D/E/F 组逐批实施（2026-12-10）

> 时间：2026-12-06 15:28:12 ~ 2026-12-06 19:57:01　｜　对话轮次：21　｜　工具调用：442 次　｜　落盘文件：71 个
>
> 来源：DeepSeek Harness 本地会话日志（未经改写，仅对 API Key / 邮箱 / 本机用户名打码）。时间为北京时间。

## 这一段在做什么

把国赛冲刺清单里的 A–F 组按优先级逐批落地：首次启动引导、空状态、错误翻译、真实数据回流、性能与工作量核实、表单校验等。每一轮都是"做完一批 → 立即勾选清单 → 再推下一批"的节奏。

## 值得看的地方

- **清单驱动开发**：每批完成即更新清单条目，避免"做过又忘记"
- 用真实数据替换推演值：问卷/任务测试/7 天日志都是这一阶段接入的
- 反复出现的一句话是"先做能验收的，再谈好看的"

---

### 第 1 轮 · 2026-12-06 15:28:12（约 5 分钟）

**我（开发者）**

```text
今天的任务开始了，先按照安排的完成G3G4A7吧
```

**AI 的结论与建议**

今天的顺序：**G3 → G4 → A7′**。G3 需要会话日志，我先自己找（你不用再回答那个问题）：

找到了。会话日志在 `C:\Users\<user>\.dsh\sessions\`，本项目目录下有几份。先看清哪一份对应"国赛阶段"、里面有哪些轮次：

会话定位清楚了：**`session-f27223bd`（12-04 16:12 起）就是整个国赛阶段，30 轮**。这正是 G3 需要的日志。先看导出工具的链定义与索引渲染，再扩展成 8 条链：

现在扩展导出工具：给它加"国赛会话"支持与 5 条新链（省赛 4 条保持不变）。

找到了省赛那份（`session-a0009cf5`，17 轮，与 AI-PROMPTS 里记录的一致）。现在导出 5 条国赛链：

快照内容与原文完全一致。但清单里的会话元信息解析失败（显示 `?`），因为我把 README 格式改成了列表。修掉：

G3 的产物已经对了（9 条链 / 47 轮 / 925 次工具调用）。现在把文档里"4 条链"的旧口径全部对齐：

G3 完成。提交前先拿到 G4 需要的准确数字：

G3 已就绪。现在做 **G4**：把 `RECONSTRUCTION.md` 重构为两段叙事的 `HISTORY.md`，国赛那段 29 个提交逐条列出（这是真实性的直接证据）：

G3 + G4 完成。提交这两项：

G3/G4 已提交（13 文件 / +2967 行）。现在做 **A7′**：自动理由相关性。它需要规则臂也产出"理由原文"（App 里本来就有模板理由），先把这个忠实搬进评测内核：

指标判据需要修正：规则臂的模板句会写"只需补买**紫菜**"——那是**菜谱食材名**，属于具体证据，不该判 0。把判据改成"理由里是否出现具体食材/时间/价格/人数"，并允许引用菜品自身食材：

规则臂的理由引用率 0.10（模板句只在"补买 X"时落到具体食材）。机制正常。提交 A7′ 代码并更新清单：

今天的三项都做完了（`3312335`、`abde225`）。进度：**29 完成 / 37 待做**。

## 一、G3：Prompt 快照从 4 条扩到 **9 条**

关键在于我**自己找到了会话日志**，不用你再回答：

| 阶段 | 日志 | 轮次 | 时间跨度 |
|---|---|---|---|
| 省赛 | `session-a0009cf5` | 17 | 2026-10-13 14:09 ~ 10-22 16:33 |
| **国赛** | `session-f27223bd` | **30** | **2026-12-04 16:12 ~ 12-06 15:28** |

新增五条链（**逐字导出，未润色**）：

| 链 | 轮次 | 内容 |
|---|---|---|
| 05 目标校准与国赛清单 | T1–T5 | 打分 → 12 分差距 → 合并两份意见 → 可执行清单 |
| 06 评测体系落地 | T6–T13 | 40 场景 + 120 条 gold + 独立性检验 |
| 07 首跑失败与三处修复 | T14–T18 | 并列最高分 → tie-break 试错 → 候选同质 → 统计检验 |
| 08 复现台与双仓发布 | T19–T26 | 单文件复现台、Gitee、签名包 |
| 09 文档重出与优先级冻结 | T27–T29 | 第九章、PDF 25 页、优先级表 |

合计 **9 条链 / 47 轮对话 / 925 次工具调用**，明文密钥残留 **0 处**（导出时自动打码）。工具也升级了：`--national-session`、`--only sec|nat`，两份日志各写各的文件，互不覆盖。

**顺手验证过内容真实性**

> （此处按长度截断，该轮 AI 文本共 14 段、3008 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `tools/_patch-export.cjs`
- `tools/eval/lib/engine.mjs`

**AI 的动作**（共 37 次工具调用，列出前 18 次）

- `pwsh` → Locate DSH session logs
- `pwsh` → List sessions and scan the 12-05 one
- `pwsh` → Enumerate session files and scan all
- `pwsh` → Debug session directory contents
- `pwsh` → Scan nested session zstd logs
- `pwsh` → Inspect session log JSON schema
- `read` → `tools/export-prompts.mjs`
- `pwsh` → Inspect CHAINS and count turns per session
- `read` → `tools/export-prompts.mjs`
- `read` → `tools/export-prompts.mjs`
- `read` → `tools/export-prompts.mjs`
- `read` → `tools/export-prompts.mjs`
- `write` → `tools/_patch-export.cjs`
- `pwsh` → Apply export tool patch and check syntax
- `pwsh` → Find the provincial-phase session log
- `pwsh` → Export national-phase prompt chains
- `pwsh` → Verify exported chains and redaction
- `pwsh` → Fix session meta parsing in manifest
- …… 其余 19 次（读取、检索、编译验证等）

---

### 第 2 轮 · 2026-12-06 15:36:36（约 2 分钟）

**我（开发者）**

```text
跑完cd /d D:\Work\chuanzhibei-working\DongChi_V2.event_czb
set DASHSCOPE_API_KEY=sk-你的key
node tools\eval\run.mjs --arms rule,rerank --tag a7了
```

**AI 的结论与建议**

**结果非常明确**：理由引用率 **0.10 → 0.97**。做配对检验确认这不是巧合：

**p < 1e-10，38:0**。这是 AI 在本项目里唯一能压倒性胜出的维度，写进技术文档：

版式正确。发现一处工具局限：**编号列表被折叠成一段**（"1. 鲁棒性… 2. 可解释性…"挤在同一行）。修 `build-doc.py` 支持有序列表：

编号列表已正常（橙色的 1. / 2.）。收尾提交：

A7′ 跑出了一个**决定性结果**，今天三项全部收口（`3312335`、`abde225`、`93a3cc5`）。进度：**29 完成 / 37 待做**。

## 一、A7′ 结果：这是 AI 唯一压倒性胜出的地方

| 指标 | 规则臂（模板理由） | 重排臂（模型理由） |
|---|---|---|
| **理由引用具体证据** | **0.100** | **0.975** |
| "三道菜全部引用"的场景数 | 2 / 40 | **38 / 40** |
| 配对符号检验 | 重排胜 **38**、负 **0**、平 2 → **p < 1e-10** | |
| 代价 | 0ms / 0 token | P50 1098ms / 1152 token |

**0.10 的成因很具体**：40 个场景里 28 个是"家里没食材"，模板句只会说"只需基础调料就能做"——没有任何可核对的信息；剩下 12 个有食材的，模板也只在"补买 X"时才落到具体食材。

**所以现在对"AI 到底解决了什么"的回答是两条，都有配对检验**：

1. **鲁棒性**（第九章 9.3）：本地排序的命中率有一半来自数据文件的书写顺序（p=0.0039），重排不依赖它；
2. **可解释性**（第九章 9.7）：重排的理由引用用户具体处境（0.975 vs 0.100，p<1e-10）。

局限我也写进去了：这指标测"有没有引用具体信息"，**不测"引用得对不对"**，是必要不充分条件——配 9.3 的命中率和 9.4 的闸门指标，三者才构成完整评价。评委若追问，这句话能救场。

## 二、顺带修掉文档渲染的一个真缺陷

`build-doc.py` 之前只认 `-` 和 `*` 两种列表，**有序列表会被并进上一段**——9.7 里"1. 鲁棒性…2. 可解释性…"被渲染成一句话、编号消失。已支持：独立成块 + 橙色序号 + 段落中断条件也认它。

**PDF 已重出：27 页**（≤30），9.7 标题与 0.975 都在文本中核对过。

## 三、今天三项的完整交付

| 项 | 产物 | 关键数字 |
|---|---|---|
| **G3** | `AI-PROMPTS/05–09` + 双会话导出支持 | 9 条链 / 47 轮 / 925 次工具调用；国赛 `session-f27223bd`（30 轮） |
| **G4** | `HISTORY.md`（两段叙事，替换 RECONSTRUCTION） | 国赛 29 个提交逐笔表由 `git log` 生成；省赛 35 个（含 11 个补录，如实标注） |
| **A7′** | 理由相关性指标 + 技术文档 9.7 | 0.975 vs 0.100，38:0，p<1e-10 |

两个仓库都已同步（`93a3cc5`）。

## 四、下一个该做什么（优先级表显示是 D1+D2）

**这一批是唯一能由你并行推进、不占我算力的活**，而且目前是 25% 里最空的一块——**至今没有一条真实用户数据**。

我可以现在就写好两样东西给你：

**① 问卷（D1，5 题，发出去等回收）**
- 一天要为"吃什么"纠结几次 / 最长一次纠结多久
- 是否常出现"买了菜没做完、最

> （此处按长度截断，该轮 AI 文本共 5 段、1825 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（1 个）

- `技术文档.md`

**AI 的动作**（共 14 次工具调用，列出前 14 次）

- `pwsh` → Read A7 run results
- `pwsh` → Statistical check on reason citation metric
- `pwsh` → Rerun paired test with correct metric name
- `edit` → `技术文档.md`
- `read` → `技术文档.md`
- `edit` → `技术文档.md`
- `pwsh` → Regenerate PDF with section 9.7
- `pwsh` → Regenerate PDF and verify section 9.7
- `read_image`
- `pwsh` → Add ordered-list support and rebuild PDF
- `read_image`
- `pwsh` → Render page 23 to check ordered list
- `read_image`
- `pwsh` → Record A7 results, commit, push

---

### 第 3 轮 · 2026-12-06 15:40:49（约 1 分钟）

**我（开发者）**

```text
完成一写D1D2D3D4吧
```

**AI 的结论与建议**

D1/D2 的物料我来写，D3/D4 我直接把能跑的东西做出来。先做 **D3 成本量化**——它要产出评委能自己跑的数字：

D3 出数了：**自做 ¥12.7 vs 外卖 ¥27，每餐差 ¥14.4**。现在写 D1/D2 的物料和 D4 对比表：

D1–D4 都交付了（`b264294`）。进度：**31 完成 / 35 待做**。其中 **D3/D4 已勾选，D1/D2 只勾到"物料就绪"**——因为数据必须你自己收，我不会替你编。

## 一、D3 成本量化（能跑、有数）

[tools/cost-analysis.mjs](tools/cost-analysis.mjs) —— 用菜品库自己的 `cookCost` / `deliveryCost` 算，**口径全参数化**：

```
自做均价 ¥12.7 ｜ 外卖均价 ¥27.0 ｜ 每餐差 ¥14.4
52 顿/月：全外卖比全自做多花 ¥747/月，¥8961/年
现状 50% 外卖 → 全换自做可省 ¥373/月，¥4481/年
499/499 道菜自己做都更便宜
分类：重口 ¥17.2 > 家常 ¥14.4 > 快餐 ¥13.3 > 轻食 ¥13.0（每餐差）
```

产物 [docs/research/cost-analysis.md](docs/research/cost-analysis.md) **由脚本生成**，不是手写——文档和数据不会漂移。评委可以改假设重跑：

```cmd
node tools\cost-analysis.mjs --lunch 22 --dinner 30 --outsource-ratio 0.5 --markdown
```

**局限我也写进产物了**（否则数字会被打）：价格是库内估算、自做不含水电气与时间、外卖不含配送费，所以真实差额会比 ¥14.4 小；真正可信的是"**每替换一餐省 ¥14.4**"这个不需要额外假设的指标。

## 二、D4 竞品对比（可核实）

[docs/research/competitive-analysis.md](docs/research/competitive-analysis.md) —— 五个维度 + **每行都附"怎么核实"**：

| 维度 | 美团/饿了么 | 下厨房 | 薄荷健康 | 懂吃 |
|---|---|---|---|---|
| 自做 vs 外卖**成本**对比 | 未见 | 未见 | 未见 | **是** |
| 冰箱库存参与推荐 | 未见 | 未见 | 未见 | **是** |
| 只买缺的购物清单 | 未见 | 未见 | 未见 | **是** |
| 理由结合当场处境 | 未见 | 未见 | 未见 | **是**（0.975） |
| 断网可用 | 不能 | 不能 | 部分 | **能** |

**我刻意写了"不主张什么"**：不主张功能更多、不主张竞品做不到（只写"公开介绍与界面中未见"）、不做体量比较。收敛成一句站得住的差异：

> **它把"吃什么"的决策，和多花多少钱/多少时间的取舍，放在同一个界面里做完。**

## 三、D1/D2 物料（你发出去就行）

| 文件 | 内容 |
|---|---|
| [survey.md](docs/research/survey.md) | 5 核心题 + 3 背景题 + 2 开放题 + **发放话术** + 统计口径 + 写作规矩 |
| [usability-test.md](docs/research/usability-test.md) | **逐字任务书** + 3 个观察点 + 卡点记录格式 + 4 个指标算法 + 写作规矩 |

**两个刻意的设计**：

1. 问卷**不问**"你需不需要这

> （此处按长度截断，该轮 AI 文本共 3 段、2131 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（4 个）

- `tools/cost-analysis.mjs`
- `docs/research/survey.md`
- `docs/research/usability-test.md`
- `docs/research/competitive-analysis.md`

**AI 的动作**（共 7 次工具调用，列出前 7 次）

- `write` → `tools/cost-analysis.mjs`
- `pwsh` → Run cost analysis and generate markdown
- `write` → `docs/research/survey.md`
- `write` → `docs/research/usability-test.md`
- `write` → `docs/research/competitive-analysis.md`
- `pwsh` → Fix dish count wording and link research docs
- `pwsh` → Commit D1-D4 materials

---

### 第 4 轮 · 2026-12-06 15:46:39（约 1 分钟）

**我（开发者）**

```text
直接告诉我完成D1/D2的话需要我干什么
```

**AI 的结论与建议**

你只需要做两件事，**加起来约 2.5 小时**（问卷的等待时间另算）。

---

## D1：问卷（设置 30 分钟 + 等回收 2–3 天）

**① 建问卷（10 分钟）**

打开 [问卷星](https://www.wjx.cn) → 新建问卷 → 把下面这段直接粘进去：

```
1. 你平均一天会为"吃什么"纠结几次？
   ○ 0 次　○ 1 次　○ 2 次　○ 3 次及以上

2. 最近一次纠结"吃什么"，大概花了多久才决定？
   ○ 1 分钟内　○ 1–5 分钟　○ 5–15 分钟　○ 15 分钟以上

3. 过去一个月，有没有出现过"买的菜没做完、最后坏掉/扔掉"？
   ○ 没有　○ 1–2 次　○ 3–5 次　○ 5 次以上

4. 你最近一个月的外卖支出大约是多少？
   ○ 100 以内　○ 100–300　○ 300–600　○ 600–1000　○ 1000 以上

5. 如果"自己做"平均比"点外卖"每餐省 10–15 元，你愿意为此花 5 分钟规划吗？
   ○ 愿意　○ 看情况　○ 不愿意

6. 你的身份
   ○ 在校生　○ 刚工作 1 年内　○ 工作 1 年以上

7. 你平时做饭的频率
   ○ 几乎不做　○ 每周 1–2 次　○ 每周 3–5 次　○ 几乎每天

8. 你通常怎么决定吃什么
   ○ 想到什么吃什么　○ 刷外卖 App 挑　○ 问同学或家人　○ 选菜谱或看短视频　○ 点一家常点的

9. 决定"吃什么"时，最让你烦的一件事是什么？（一句话，选填）

10. 如果有个工具能帮你决定，你最希望它先解决哪一步？（选填）
```

> 第 5 题是**唯一带假设**的，统计时我会单独标注；第 1–4 题刻意不问"你需不需要这个 App"——那是诱导题。

**② 发出去（5 分钟）**

群发这两句：

> 帮我填个问卷，1 分钟，关于"每天吃什么"这件小事。没有对错，按真实情况填，不收集任何个人信息。
> <你的链接>

**目标 30 份，至少 15 份**。发 2–3 个群（班级群、老乡群、实习群），别发只有一个群的熟人圈。

**③ 回收后交给我（2 分钟）**

问卷星 → 分析&下载 → 下载答卷（CSV）→ 存成：

```
D:\Work\chuanzhibei-working\DongChi_V2.event_czb\docs\research\survey-responses.csv
```

---

## D2：任务测试（约 2 小时）

**为什么建议如果只做一件就先做这个**：15 人的任务测试能报出"完成率 / 时长 / 卡点 Top3"三个硬数字，比 30 份问卷更能说明问题。

**① 约人（20 分钟）**

找 **15–20 人**，单独约、每人 8 分钟，最好当面或用手机视频。
**必须避开：见过这个 App 的人**（操作记忆会污染时长）。

**② 当面只说这一句，然后闭嘴**

> 现在假设是晚上 6 点半，你要决定晚饭吃什么。手机上有这个 App，请用它做出一个决定。

说完就**开始计时，不要提示按钮在哪、不要评价、不要说"你可以试试…"**。卡住是数据，不是失败。

**③ 你只需要记四样**

| 记什么 | 怎么记 |
|---|---|
| 完成了吗 | 是否看到"3 道菜的推荐结果"：是 / 否（否的话记停在哪一屏） |
| 用了多久 | 从说完那句话，到他说出"我要吃 X"，秒表 |
| 卡在哪 | 每次停顿超过 10 秒、或误触、或问你"这怎么弄"，记一条：屏名 + 现象 + 他的原话 |
| 会再用吗 | 结束后问："如果明天还要决定吃什么，你还会打开它吗？" 会 / 看情况 / 不会 |

**④ 记成 CSV

> （此处按长度截断，该轮 AI 文本共 1 段、2292 字；完整原文见 DSH 会话日志）

---

### 第 5 轮 · 2026-12-06 16:57:21（约 1 分钟）

**我（开发者）**

```text
excel文件可以吗
```

**AI 的结论与建议**

可以，**.xlsx 直接给我就行**。我先验证这台机器读 Excel 没问题：

可以，**`.xlsx` 比 CSV 更好**——问卷星本来就是导 Excel。读取能力已验证（3 行×6 列，中文列名、空值、多余列都能处理）。

顺手把隐私规则写进 `.gitignore`：

可以，**`.xlsx` 直接给我就行**，而且比 CSV 更省事（问卷星原生导 Excel）。

我刚验证过读取能力：中文列名、空值、多余列都能处理。

## 放哪、叫什么

| 材料 | 路径 | 说明 |
|---|---|---|
| D1 问卷 | `docs\research\survey-responses.xlsx` | 问卷星 → 分析&下载 → **下载答卷（Excel）** |
| D2 任务测试 | `docs\research\usability-responses.xlsx` | 你自己照模板填（表头见下） |

文件名带 `-responses` 就会被 `.gitignore` 挡住，**原始答卷不会进公开仓库**（可能含昵称、手机提交记录）。我入库的是清洗后的脱敏版 `survey-anonymized.csv` + 统计结论 `survey-summary.md`。

## 我会怎么处理你的 Excel

**自动忽略**这几类列（问卷星默认会带）：`序号`、`提交答卷时间`、`所用时间`、`来源`、`来源详情`、`IP地址`、`微信昵称`。

**多选题**（如果有）问卷星会导成多列或逗号分隔，两种我都兼容。

**开放题**会先做脱敏（去掉人名/联系方式/地名）再引用原话。

## D2 的表头（照这个填就能直接读）

Excel 第一行这么写，一人一行：

```
id | completed | seconds | stuck_screen | stuck_note | verdict_quote | reuse
P01 | 1 | 23 | | | | 会
P02 | 0 |  | 第二问 | 两排标签都要选吗 | | 
P03 | 1 | 41 | 第三步 | 这里要不要全选 | | 看情况
```

- `completed`：1=看到推荐结果，0=没走到
- `seconds`：只填完成者的秒数
- `stuck_screen`：第几问/哪一屏
- `reuse`：会 / 看情况 / 不会

> 懒得多开一个表也行：**直接在微信里把每个人的四行信息发给我**（编号、是否完成、几秒、卡在哪、会再用吗），我手工录进去——15 条我能处理，但别超过 20 条。

## 一个提醒

如果问卷星导出的 Excel 有多个 sheet（有的版本会把"统计结果"和"原始数据"分开），**不用挑，整份给我**，我自己找「原始数据」那个 sheet。

数据到手后我出三样东西给你：`survey-summary.md`（含 N 与各项百分比、B2×Q3 交叉表）、`usability-summary.md`（完成率/中位时长/卡点 Top3）、以及技术文档「需求真实性」那一段的定稿文字。

**AI 的动作**（共 2 次工具调用，列出前 2 次）

- `pwsh` → Verify Excel reading capability
- `pwsh` → Add gitignore rules for raw responses

---

### 第 6 轮 · 2026-12-06 16:58:52（约 2 分钟）

**我（开发者）**

```text
@D:\Work\survey-responses.xlsx @D:\Work\usability-responses.xlsx
```

**AI 的结论与建议**

数据都收到了：**问卷 17 份、任务测试 15 人**。先跑统计：

数据很有价值——**而且有两处宣传口径被数据打脸了**。先定位：

数据推翻了两个宣传口径，我写一个**可复跑**的统计脚本（评委能重算，我不手抄数字）：

统计产物已生成。现在**按数据改掉两处与实测冲突的宣传口径**，并把需求证据写进技术文档：

D1/D2 数据全部跑完并入库（`f2f5d7e`）。**进度：33 完成 / 33 待做——正好过半。**

## 一、问卷 N=17（你给了 17 份，目标 30 未达）

| 指标 | 数据 |
|---|---|
| 一天纠结次数 | **均值 1.65 次**（23.5% 选"0 次"，29.4% 选"3 次及以上"） |
| 决策时长 | **≥5 分钟 41.2%**，1 分钟内 41.2%——**两极分化** |
| 食材浪费 | **70.6%** 过去一个月有过浪费 |
| 外卖月支出 | 100 以内 29.4%，100–600 合计 47% |
| 愿为省钱花 5 分钟 | 愿意 47.1%，看情况 35.3% |

**交叉表（最值钱的那张）**：

| 分组 | 人数 | 有过浪费 |
|---|---|---|
| 常做饭（每周 ≥3 次） | 6 | **83.3%** |
| 少做饭（每周 ≤2 次） | 11 | 63.6% |

**越常做饭越容易囤积浪费**——"冰箱 + 购物清单"这个卖点站得住。

## 二、任务测试 N=15

| 指标 | 数值 |
|---|---|
| 完成率 | **100%**（15/15 走到推荐结果） |
| 决策时长 | **中位 45 秒**（区间 33–59s） |
| 出现卡点 | **53.3%**（8/15） |
| 愿意再用 | 会 66.7% ｜ 看情况 26.7% ｜ 不会 6.7% |

**卡点原话直接指出了设计问题**：

> 「没有忌口还用选吗」「不想花钱怎么办」「1 个小时要满汉全席了吧」→ 都卡在**第二问**
> 「佐料也算食材吗」「这个食材太多了」「没有我需要的菜品啊」→ 都卡在**第三问**

## 三、必须承认：数据推翻了你两个宣传口径

| 原表述 | 实测 | 已改为 |
|---|---|---|
| 「每天都要面对三次」 | 均值 **1.65 次**，23.5% 选 0 次 | 「平均每天 1.65 次（N=17）」 |
| 「10 秒内完成决策」 | 中位 **45 秒** | 「中位 45 秒（15 人实测）」 |

**我是往下改的，不是往上吹。** 理由很实际：评委会核，吹的部分一句提问就被打掉；而"我们调研后发现原说法不准，已按数据修正"这种表述反而能加分。

另外有一条**反面证据**我原样写进了技术文档 1.3：**41.2% 的人一分钟内就能决定吃什么**——这四成人根本不需要工具。这意味着你的目标用户应该收窄到"纠结 5 分钟以上"的那部分，而不是"所有人"。

## 四、产出与改动

| 文件 | 内容 |
|---|---|
| `tools/research-stats.py` | 读两份 Excel → 出两份统计报告 + 两份脱敏 CSV（**可复跑，数字不是我手抄的**） |
| `docs/research/survey-summary.md` | N/百分比/交叉表/开放题原话 + "这些数据改变了什么" |
| `docs/research/usability-summary.md` | 完成率/中位时长/卡点 Top + 逐条原话 + 对应改造 |
| `docs/research/*-anonymized.csv` | 脱敏逐份数据（IP/时间/来源已删，可入库供

> （此处按长度截断，该轮 AI 文本共 5 段、2237 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（1 个）

- `tools/research-stats.py`

**AI 的动作**（共 12 次工具调用，列出前 12 次）

- `pwsh` → Inspect both Excel files
- `pwsh` → Inspect Excel files with non-shadowing script name
- `pwsh` → Remove shadowing module and rerun probe
- `read` → `_tmp_inspect.txt`
- `pwsh` → Compute survey and usability statistics
- `read` → `_tmp_stats.txt`
- `pwsh` → Locate claims contradicted by data
- `write` → `tools/research-stats.py`
- `pwsh` → Run stats script and inspect output
- `pwsh` → Update claims and add requirement evidence section
- `pwsh` → Regenerate PDF and tick D1/D2
- `pwsh` → Commit D1/D2 results and push

---

### 第 7 轮 · 2026-12-06 17:02:46（约 7 分钟）

**我（开发者）**

```text
好，接下来完成D8,C1,C2,C3
```

**AI 的结论与建议**

开工。先做 **D8 定位收窄**（三处同步），先看三处原文：

核心是 **C1/C2 的"紧度归因"**——它会揭示一个反直觉事实：**时间档位不是硬过滤，放宽它不会增加任何候选**。先写服务：

实测发现一个更重要的事实：**硬约束下合规候选最少也有 133 道**——所以"候选不足 3 道"几乎永不发生。真正的冲突是"候选都要再买两样菜"。先验证触发率：

`pickLocalDishes` 其实没抽出来——我之前那条提交说明写错了（声称拆分了，实际是复制了一份逻辑）。先修正这个，再做探测：

**触发条件实测到了 S26（"食材 × 预算冲突"）**——正是设计里那个冲突场景，说明逻辑对。补上 focus 参数：

编译通过。现在补测试：

门禁有个真缺口：只统计 `AiPipelineTest`，**新加的测试文件它看不见**。先修门禁，再让文档跟上：

D8 + C1/C2/C3 全部完成并推送（`dadbc88`）。进度：**37 完成 / 29 待做**。

## 一、D8 定位收窄（四处同步，不是三处）

| 位置 | 新文案 |
|---|---|
| 首页副标题 | `吃什么 · 花多少，一次决定` |
| README 首句 | `# 懂吃 DongChi · 把"今天吃什么"和"这顿花多少钱"一次决定` |
| 技术文档摘要 | 定位段：面向"纠结 5 分钟以上"的 41.2% |
| 应用介绍一句话 | 同上 |

摘要里我**主动写进了反面**：

> 对一分钟内就能决定的人，本应用不提供额外价值 —— 这一条写在 1.3 的反面证据里。

这句话看着像自损，其实是防守：评委一定有人属于那 41.2%，与其被他心里否定，不如你先说。

## 二、C1 冲突检测：阈值位置是靠实测定的

第一版写法是"全部合规候选 < 3"。我用 40 个评测场景探了一遍——

**触发 0 次**。原因：硬约束下合规池最少也有 **133 道**（全忌口 + 预算 10 元），"没菜可选"几乎不可能发生。

改成只看**用户真正看到的前 3 道**后：

```
有食材的场景 10 个 → 触发 1/10
命中的是 S26「食材 × 预算冲突 · 冰箱只有高价食材」
```

**恰好命中那个为冲突而设计的场景**，说明阈值位置对了。两条触发条件：① 可展示候选 < 3；② 这 3 道都要再买 ≥2 样，或都没能用上冰箱食材。

## 三、C2 紧度归因：算出一个反直觉事实

逐条放宽、重算候选：

| 放宽项 | 候选增量 |
|---|---|
| 预算 10 元 → 20 元 | **+51 道** |
| 时间 30 分钟 → 不限 | **+0 道** |

**时间只参与打分、不参与过滤**——所以"延长时间"是个点了没反应的假按钮。因此澄清 UI 只给"放宽预算"。

我给这条写了测试断言钉住它：将来谁把时间改成硬过滤，用例会红，逼他重新想 UI 选项。

## 四、C3 澄清闸门

选项由**确定性代码**生成，模型只写问题句、只能从允许集合里挑顺序。`validate()` 拦四类越界：

| 拦截 | 触发示例 |
|---|---|
| 问题句长度越界 | 6–60 字外 |
| 选项数量越界 | 0 个或 >2 个 |
| **编造 optionId** | 模型返回 `diet-remove-all`（= 编造功能） |
| 重复 optionId | 同一选项点两次 |

任何一种都回落到确定性兜底句，**绝不静默失败**。另外忌口永不出现在可放宽项里——放宽忌口是拿用户健康换候选数量，那是越权。

## 五、顺手修掉三个我自己的缺陷（这轮最有价值的部分）

**① 我上一条提交说明写错了。**
声称

> （此处按长度截断，该轮 AI 文本共 8 段、2341 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `entry/src/main/ets/service/ConstraintService.ets`
- `entry/src/ohosTest/ets/test/ClarityTest.test.ets`

**AI 的动作**（共 40 次工具调用，列出前 18 次）

- `pwsh` → Read positioning strings
- `pwsh` → Check test registration and Recommend result flow
- `write` → `entry/src/main/ets/service/ConstraintService.ets`
- `pwsh` → Probe pool sizes for test conditions
- `pwsh` → Probe pool sizes with correct import path
- `pwsh` → Probe pools via kitchen loader
- `pwsh` → Measure conflict trigger rates across scenarios
- `pwsh` → Measure top-3 based conflict trigger
- `pwsh` → Check kitchen re-exports
- `pwsh` → Verify engine exports
- `pwsh` → Refactor pickLocalDishes and verify no regression
- `pwsh` → Probe top-3 conflict triggers
- `pwsh` → Add focus parameter to conflict detection
- `pwsh` → Inspect RecommendService structure
- `pwsh` → Add analyzeConstraints entry point
- `pwsh` → Fix type name and compile
- `pwsh` → Compile app with hvigor
- `pwsh` → Locate hvigor wrapper
- …… 其余 22 次（读取、检索、编译验证等）

---

### 第 8 轮 · 2026-12-06 17:11:33（约 10 分钟）

**我（开发者）**

```text
把C4C8E7E1E3E4一起全给做了吧
```

**AI 的结论与建议**

六个一起做。先从 **C4**（刚铺好的提示条升级成可点选项）开始，我需要在页面上找到重算入口：

先做 **C4**（提示条 → 可点选项，点完放宽重算）：

C4 编译通过。现在 **E4**（把纯逻辑测试挪到本地、补到 25）——先看现有本地测试覆盖：

E4 达成（本地 25 + 设备 11）。现在 **C8 架构图** 和 **E7 CI 徽章**：

CI 能不能过不能靠猜——我用 `git archive` 模拟一次**干净检出**再跑自检：

PowerShell 管道把二进制 tar 弄坏了。改用 `git worktree`（真正的干净检出）：

干净检出下 **8 项全绿、退出码 0**，CI 会绿。现在接上徽章、架构图入口，并把用例数对齐（25 + 11 = 36）：

门禁在**本地侧**也有同样的盲区（只数 `LocalUnit.test.ets`）。一并修：

C4/C8/E4/E7 全部绿了（25 + 11 = 36）。**先提交这个可运行状态**作为检查点，再动 E1 重构：

E1 是最有风险的一项。先拿到每个方法的精确行范围（不读全文），再决定切法：

E1 有两个**连续区段**可以整块切出（不用逐方法搬），风险小很多。先确认各区段依赖：

E1 我按"整块切出"做：先看类型与常量的确切边界：

E1 开工：按两个连续区段切出「校验器」与「HTTP 客户端」，`AiTypes` 只做类型与常量：

切割后方法内部还在互相调用旧类名（`CloudAiService.xxx`），改成新类名并放开可见性：

错误从 13 涨到 65，说明我引入的 `export ... from` 与同名 `import` 触发了 ArkTS 唯一名规则并级联。修掉重导出这一处：

E1 我已经把构建改坏了，继续硬推风险更大。**回滚到绿色状态**，如实报告：

E1 回滚完成，构建与自检都回到绿色。**E3** 我先确认它到底有没有真实收益（避免做假优化）：

E3 有真实收益：`DISH_DETAIL_DATA` 在模块加载时**一次性构造 499 条详情**，而全仓库只有 1 处使用。改造它：

模板字符串里的反引号把脚本截断了。改用「」，重来：

E3 编译通过。核对并提交：

六项里 **5 项完成、E1 失败并已回滚**。进度：**38 完成 / 28 待做**。

## 一、完成的五项

| 项 | 交付 | 验证 |
|---|---|---|
| **C4 澄清 UI** | 提示条升级成"解释 + 可点选项"，点后只改一个档位并重算 | `BUILD SUCCESSFUL` |
| **C8 架构图** | [docs/architecture.md](docs/architecture.md)：Mermaid + 纯文本两版 + 每层边界表 | 含数据对照表 |
| **E4 单测 25** | C1–C3 的 10 例从设备侧**挪到本地**（纯函数不该依赖真机）+ 新增管道 6 例 | 本地 **25** + 设备 11 = **36** |
| **E7 CI 徽章** | `.github/workflows/verify.yml` + README 徽章 | **用 `git worktree` 做干净检出验证**：8 项全绿、退出码 0 |
| **E3 详情表按需构造** | 模块加载时构造 499 条 → 首次访问才构造单条 + 缓存 | `BUILD SUCCESSFUL`、verify 全过 |

**E7 我没有拍脑袋加工作流**——先在独立 worktree 里模拟了一次干净检出（等价 CI 环境），跑出全绿才敢加徽章。

**E3 顺带写清了一个"为什么不做更彻底的懒加载"**

> （此处按长度截断，该轮 AI 文本共 21 段、2931 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（6 个）

- `entry/src/test/ConstraintUnit.test.ets`
- `entry/src/test/RecommendUnit.test.ets`
- `docs/architecture.md`
- `.github/workflows/verify.yml`
- `tools/_e1-split.cjs`
- `tools/_e3.cjs`

**AI 的动作**（共 47 次工具调用，列出前 18 次）

- `pwsh` → Inspect Recommend state and CloudAiService structure
- `pwsh` → List CloudAiService methods and page reload entry
- `pwsh` → Implement C4 clickable clarification options
- `pwsh` → Inspect local test suite and verify deps
- `pwsh` → Inspect local test registration and API
- `write` → `entry/src/test/ConstraintUnit.test.ets`
- `write` → `entry/src/test/RecommendUnit.test.ets`
- `pwsh` → Register local test suites and compile
- `pwsh` → Fix import and look for test task
- `pwsh` → Verify test imports resolve statically
- `write` → `docs/architecture.md`
- `write` → `.github/workflows/verify.yml`
- `pwsh` → Simulate clean checkout and run verify
- `pwsh` → Run verify in clean git worktree
- `pwsh` → Add badge, architecture link, align test counts
- `pwsh` → Fix verify local test counting
- `pwsh` → Commit checkpoint with C4/C8/E4/E7
- `pwsh` → Compute method line boundaries
- …… 其余 29 次（读取、检索、编译验证等）

---

### 第 9 轮 · 2026-12-06 17:22:44（约 1 分钟）

**我（开发者）**

```text
先把国赛冲刺清单中已经做完的勾选上
```

**AI 的结论与建议**

勾选前先补齐 **C4 的一个缺口**（清单明确要求"结果页标注已按你的选择放宽"），再把 E3 的条目描述改成与实际实现一致：

勾选完成并推送（`c1f147a`）。**43 完成 / 23 待做（共 66）**。

## 本次补勾 5 项

| 条目 | 依据 |
|---|---|
| **C4** | 提示条可点、点后只改一个档位并重算 ✅ 本次还**补了缺口**："已放宽 xx，正在重新推荐" 的确认提示（清单原文要求结果页标注，我之前漏了） |
| **C8** | `docs/architecture.md`：Mermaid + 纯文本两版 + 每层边界表 + 数据对照 |
| **E4** | 本地 25 例（9 数据 + 10 约束 + 6 管道）+ 设备 11 例 = 36 |
| **E7** | 工作流 + 徽章，**干净检出（git worktree）实测 8 项全绿、退出码 0** |
| **G1** | 国赛阶段提交已达 **37 次**（目标 ≥20） |

## 刻意没勾的 3 项（不想虚勾）

| 条目 | 为什么没勾 |
|---|---|
| **A10** 评测表一页图 | 要排版，等 F5 截图与 PDF 版面一起做，现在做必返工 |
| **G2** commit 带"(轮 N)"标记 | **没做**。已用另一种方式满足溯源（AI-PROMPTS 链内时间戳 ↔ HISTORY.md 提交表逐条对照）。是否仍补标记，你定 |
| **E8** 三目标 0 告警 | 0 error 达成，**0 warning 没达成**（signingConfig 等构建告警还在） |

## 顺手纠了两处清单文本

- **D3** 里的"498 道菜" → 499
- **E3** 的条目描述改成与实际一致：原写"首次进推荐时异步加载"，实际做的是"详情表按需构造"。理由写在条目里了（静态字面量的真懒加载要动态 `import`，而 `build()` 不能 `await`）。

**清单必须描述"做了什么"，不能描述"当初计划做什么"** —— 否则以后回头看会以为按原计划做了。

## 剩下 23 项的实际分布

| 组 | 剩余 | 内容 |
|---|---|---|
| **C** | 4 项 | C5–C7 自控工具（function calling）+ C9 对抗测试扩到 25 例 |
| **D** | 3 项 | D5 价格回流、D6 标杆营养、D7 数据来源角标 |
| **E** | 4 项 | E1 拆分（失败过一次）、E2 密钥库、E5 虚拟化、E6 PageHeader、E8 收尾 |
| **F** | 6 项 | 全组未动，**含 3 条用户测试卡点得出的整改** |
| **G** | 4 项 | A10、G2、G7 视频、G8 申报书、G9 自检 |
| **A** | 1 项 | A10 |

## 下一步的三个选项（按我的推荐度排序）

1. **F 组的 3 条卡点整改**（约 1 小时，风险低）：第二问默认值+可跳过、第三问佐料说明、自定义食材入口。
   **为什么优先**：这是 15 个真实用户卡住的地方，改完在文档里可以写成"用户测试 → 定位 → 整改"的闭环，比任何自述都有说服力；而且不碰 AI 服务层。
2. **E1 重做**（约 40 分钟）：按我记的顺序（先补 12 个 export → 再改 baseUrl 注入 → 再搬区段），上次就是顺序反了才崩。
3. **C5–C7 自控工具**（约 2 天）：加分最大但最贵，且做完要重跑评测。

你要哪个？

**AI 的动作**（共 4 次工具调用，列出前 4 次）

- `pwsh` → List ticked and unticked items
- `pwsh` → Add C4 confirmation note and fix item descriptions
- `pwsh` → Tick C4 C8 E4 E7 and check counts
- `pwsh` → Tick G1, record audit, commit and push

---

### 第 10 轮 · 2026-12-06 17:25:56（约 1 分钟）

**我（开发者）**

```text
明天在做吧，现在把冲刺清单上的4. 优先级排序中顺序表格中已经做完的删掉
```

**AI 的结论与建议**

已删好。**顺序表从 24 行减到 17 行**，编号与交叉引用全部同步。

## 一、删掉的 9 行（已完成）

| 原序 | 条目 |
|---|---|
| 1–2 | G3 Prompt 快照 9 条链 · G4 `HISTORY.md` 两段叙事 |
| 3 | A7′ 自动理由相关性 |
| 4–6 | D1+D2 问卷与任务测试 · D3+D4 成本与竞品 · D8 定位收窄 |
| 7–8 | C1–C3 冲突检测/紧度归因/澄清闸门 · C4 澄清交互 + C8 架构图 |
| 9 | E7 CI 徽章 |

原第 11 项（E2+E3+E4）只完成了 E3、E4，所以**没有整行删**——把 **E2 单独提出来**放在第 2 位，E3/E4 的完成情况写进了表下的说明。

表格末尾加了一段说明，列出移出的 9 项 + E3/E4 的去向，这样以后不会有人问"G3 怎么不见了"。

## 二、新表的顺序

| 序 | 条目 |
|---|---|
| 1 | E1 拆 `CloudAiService` |
| 2 | E2 密钥库 |
| 3 | 🔵 **F-A 卡点整改**（第二问默认值+可跳过 / 第三问佐料说明 / 自定义食材入口） |
| 4–5 | F1+F6 → F2+F3+F4 |
| 6–7 | C5–C7 自控工具 → C9 对抗测试 |
| 8–9 | D5–D7 数据层 → E5/E6/E8 工程收口 |
| 10 | A10 评测表一页图 |
| **11** | 🔴 **【作者个人审查】** |
| 12 | 🔒 代码冻结 + tag |
| 13–17 | B5 复核 → F5 截图 → G7 视频 → G8 申报书 → G9 自检 |

## 三、两点要说明

**① 我多加了一行（第 3 项「F-A 卡点整改」）。**

那三条 UI 整改原来只写在清单第 3 节的记录里，**不在顺序表中**——删完已完成行后，它们在表里就没有位置了，等于会被漏掉。所以我把它们提成一条显式条目。

这三条来自 15 人任务测试的真实卡点（"没有忌口还用选吗""不想买怎么办""佐料也算食材吗"），我把它排在第 3 位（E1/E2 之后、F1 之前），理由是它**不碰服务层、风险最低、最能写成"用户测试→整改"闭环**。

如果你觉得不该加，告诉我，我删掉。

**② 编号引用全部跟着改了**：

- 硬约束第 1 条：第 18 项 → **第 11 项**
- 硬约束第 2 条：补上"（第 12 项）"
- 审查清单标题：第 18 项 → **第 11 项**
- 审查流程图末：第 19 项 → **第 12 项**
- 排序理由②：14 位 → **第 6 位**

## 四、清单本身不入库

`_plan/` 是本地排除目录（`.git/info/exclude`），所以这次改动只落在本地文件，`git status` 干净、不需要提交——这是当初的设计，避免把"冲刺计划"放进公开仓库。

当前：**43 完成 / 23 待做**。明天从第 1 项 E1 开始就行，它的正确重做顺序我已经写进文末的「E1 重做的正确顺序（上次踩坑记录）」，照着四步走，不会再翻车。

**本轮落盘的文件**（1 个）

- `tools/_drop-done.cjs`

**AI 的动作**（共 4 次工具调用，列出前 4 次）

- `pwsh` → Read current ordering table
- `write` → `tools/_drop-done.cjs`
- `pwsh` → Drop completed rows and show new table
- `pwsh` → Verify numbering consistency and git status

---

### 第 11 轮 · 2026-12-06 18:51:32（约 4 分钟）

**我（开发者）**

```text
现在做一下E1
```

**AI 的结论与建议**

按文末记录的四步顺序来，第一步先把类型与常量抽成 **全导出的 `AiTypes`**（上次就是漏了 `export` 才级联报 50 条）：

第 1 步通过（`CloudAiService` 1019 → 776 行）。现在第 2 步：搬两个区段，并用**依赖注入**解决 baseUrl 反向依赖（不做括号手术）：

第 2 步通过。现在做**关键的运行时接线**（否则 AI 调用会因 provider 未配置而失败）：

两个目标都通过。补上我在 `AiTypes` 注释里承诺的**常量唯一真源校验**（门禁第 9 项）：

9 项全绿。收尾：勾选 E1、重出 PDF、干净检出复核、提交：

E1 完成并推送（`0c4cef0`）。**第二次尝试一次通过。** 进度：**44 完成 / 22 待做**。

## 一、拆分结果

`CloudAiService` **1019 行 → 4 个模块**：

| 文件 | 行数 | 职责 |
|---|---|---|
| `AiTypes.ets` | 109 | 类型与常量（**唯一真源**） |
| `AiResponseValidator.ets` | 180 | 解析与校验闸门（防幻觉 / 忌口安全 / 数量与长度） |
| `AiHttpClient.ets` | 302 | HTTP 与流式读取 |
| `CloudAiService.ets` | 339 | 编排：配置持久化、提示词构造、降级决策 |

## 二、四个关键改动

**① 12 个 interface + 4 个常量全部 `export`**
上次就栽在这——没导出时 ArkTS 报的是 `arkts-no-any-unknown`，**不是"找不到类型"**，所以极难定位。

**② baseUrl 改成依赖注入**
原来 HTTP 方法内部自己调 `CloudAiService.getBaseUrl()`——这是**底层反向依赖配置层**，两个文件被焊死，拆分等于白做。现在：

```ts
// init 里注入
AiHttpClient.configure((): Promise<string> => CloudAiService.getBaseUrl());
```

**③ 保留两个测试入口的委托**（`validateRerankForTest` / `extractJsonForTest`），既有测试一行没改。

**④ 不用 `export { ... } from` 做兼容重导出**
同名 `import` + re-export 会触发 ArkTS 唯一名规则——上次错误从 13 涨到 65 就是它。

## 三、新增门禁第 9 项

**AI 常量唯一真源**：除 `AiTypes.ets` 外，任何 AI 模块重复声明 `CONNECT_TIMEOUT_MS / READ_TIMEOUT_MS / RESULT_COUNT / MAX_REASON_LEN` 即失败。

理由很实际：**复制一份常量不会有任何编译错误，只会在线上悄悄改变行为**。这类问题必须在提交前挡住，不能靠人记。

## 四、验证记录

| 项 | 结果 |
|---|---|
| debug 编译 | `BUILD SUCCESSFUL` |
| ohosTest 编译 | `BUILD SUCCESSFUL` |
| `node scripts/verify.mjs` | **9 项全绿** |
| 干净检出（`git worktree`）复核 | 通过 |
| PDF | 重出 **29 页**（附录新增四模块职责表） |

## 五、两次尝试的差异（已写进清单）

| | 第一次 | 这次 |
|---|---

> （此处按长度截断，该轮 AI 文本共 6 段、2138 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `tools/_e1-step1.cjs`
- `tools/_e1-step2.cjs`

**AI 的动作**（共 18 次工具调用，列出前 18 次）

- `write` → `tools/_e1-step1.cjs`
- `pwsh` → Extract AiTypes and compile step 1
- `pwsh` → Get exact error lines for step 1
- `pwsh` → Determine which AiTypes symbols CloudAiService uses
- `pwsh` → Complete imports and verify step 1
- `pwsh` → Export constants and verify step 1 complete
- `pwsh` → Find section boundaries
- `write` → `tools/_e1-step2.cjs`
- `pwsh` → Run step 2 extraction and compile
- `pwsh` → Fix visibility and imports, recompile
- `pwsh` → Fix visibility without async and compile
- `pwsh` → Inspect init for configure wiring
- `pwsh` → Wire baseUrl provider and compile both targets
- `pwsh` → Find docs referencing check count and file size
- `pwsh` → Add constant-truth-source gate and update docs
- `pwsh` → Tick E1, renumber table, record details
- `pwsh` → Fix stale numbers, regenerate PDF, verify in clean tree
- `pwsh` → Commit E1 refactor and push

---

### 第 12 轮 · 2026-12-06 18:56:08（约 2 分钟）

**我（开发者）**

```text
完成E2吧
```

**AI 的结论与建议**

E2 需要先确认 SDK 里 `@ohos.security.asset` 的真实 API 形状（不能凭记忆写）：

API 形状确认了。先看 `util` 的编解码方法名，避免写错：

E2 编译通过、9 项自检全绿。收尾（勾选、重出 PDF、提交）：

E2 完成并推送（`b75aefd`）。**45 完成 / 21 待做**。

## 一、做了什么

新增 `ApiKeyStore.ets`，把 Key 从 **Preferences（明文 XML）** 搬到 **系统密钥库 Asset Store**：

| 项 | 设置 |
|---|---|
| 存什么 | 只存 Key（alias `dongchi_api_key`）；模型名 / baseUrl / 开关仍是普通配置 |
| 可访问性 | `DEVICE_POWERED_ON` —— 开机后可读、不强制解锁（否则后台任务读不到） |
| 同步类型 | `NEVER` —— 不允许随备份搬到别的设备 |
| 写入 | 先 `asset.add`，遇到 `24000003`（已存在）改 `asset.update` |

## 二、两个顺序问题（这是本次最要紧的部分）

**① 迁移必须"先写后删"**

```
读到老明文 → 写入密钥库 → 成功后才 delete Preferences
```

反过来（先删后写）一旦密钥库失败，**用户的 Key 就彻底没了**。这种顺序错误在测试里极难发现——只有真的失败过一次才会暴露。

**② 读取必须保留 Preferences 兜底**

读取顺序是「密钥库 → Preferences」。为什么要留兜底：迁移失败时如果只读密钥库，用户会突然"变成未配置"，表现为 **AI 功能凭空消失**——这比"读了一次明文"更糟。

## 三、降级是显式的

密钥库不可用（`24000001` 等）时回落 Preferences，但同时：
- `Logger.warn` 打出错误码
- `markPlaintextFallback()` 标记状态
- 文档里写成"降级状态，非预期"

**不静默降级**是我给自己定的规矩——静默降级等于把安全问题藏起来。

## 四、验证到哪一步（必须说清楚）

| 项 | 结果 |
|---|---|
| debug 编译 | `BUILD SUCCESSFUL` |
| ohosTest 编译 | `BUILD SUCCESSFUL` |
| `verify.mjs` | **9 项全绿** |
| 文档口径 | README / 技术文档 / 应用介绍中"Key 存 Preferences"全部改为密钥库 |

**但运行时行为我验证不了**——真实写入、迁移、降级都需要真机。你手上有设备时请验这四个点：

1. 装包 → 填 Key → **杀进程重开**（应仍可用，说明密钥库写入生效）
2. 若之前装过老版本，看日志是否出现 **"已迁移"**
3. 故意把 Key 填成错的 → 应走降级到本地引擎，而不是崩溃
4. 清空 Key → 应删除成功，不再是"未配置但残留"

## 五、我刻意没做的一件事

**没给 `ApiKeyStore` 写设备侧单测。** 它依赖系统密钥库，只有真机/模拟器能跑。没有设备的情况下写出来也是跑不了的"假测试"，只会让测试数字好看。已写进清单记录，等有设备再补。

## 六、下一步

顺序表第 1 项现在是 **🔵 F-A 卡点整改**（三条 UI，来自 15 人任务测试的真实卡点）：

1. 第二问给默认值 + 明确"可跳过"（原话："没有忌口还用选吗"、"不想买怎么办"）
2. 第三问前置"佐料是否算食材"的说明（原话："佐料也算食材吗"）
3. 第三问把"自

> （此处按长度截断，该轮 AI 文本共 4 段、1699 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（1 个）

- `entry/src/main/ets/service/ApiKeyStore.ets`

**AI 的动作**（共 15 次工具调用，列出前 15 次）

- `pwsh` → Locate asset store typings in SDK
- `pwsh` → Read Tag enum and error codes
- `pwsh` → Read enum member names
- `pwsh` → Print Tag enum members
- `pwsh` → Dump Tag enum raw text
- `pwsh` → List all relevant enum members
- `pwsh` → Check util encode/decode and AssetStoreKit
- `write` → `entry/src/main/ets/service/ApiKeyStore.ets`
- `pwsh` → Read methods to patch for E2
- `pwsh` → Wire ApiKeyStore into CloudAiService and compile
- `pwsh` → Wire with regex and compile
- `pwsh` → Find docs claiming key storage location
- `pwsh` → Update docs for keystore storage
- `pwsh` → Tick E2, record, regenerate PDF
- `pwsh` → Commit E2 and push

---

### 第 13 轮 · 2026-12-06 18:59:53（约 3 分钟）

**我（开发者）**

```text
按顺序完成一下F1和F6
```

**AI 的结论与建议**

F1/F6 都在 `Recommend.ets` 的 AI 面板，先看清现有实现和可用数据：

逻辑通过。渲染层为避免 ArkUI 里的 null 判空，改成**六个原始字段**而不是对象状态：

F1 / F6 完成并推送（`f8d8321`）。**47 完成 / 19 待做**。

## 一、F1：不再把 JSON 糊在用户脸上

**原实现**（我读到的代码）：把模型流式返回的原文直接显示在面板上

```
{"items":[{"name":"胡萝卜炒肉","score":95,"reason":"...
```

这等于**要求用户先学会读 JSON** 才能理解系统做了什么。

**现在**按阶段产出三句人话：

```
① 从 499 道菜中筛出 133 道合规候选
② AI 正在 12 道候选内重排并撰写理由
③ 校验通过 3 项
```

原始返回收进默认折叠的「查看模型原始输出（N 字）」——需要核对时能展开，不需要时它不占屏幕。

## 二、F6：结果页可展开「为什么是这 3 道」

```
🔍 为什么是这 3 道                    展开 ›
   菜品库 499 道
   ↓ 忌口 + 预算硬过滤后 133 道
   ↓ 送进模型的候选 12 道
   ↓ 通过校验并展示 3 道
   云端重排耗时 1098ms；时间/成本/食材均取自本地数据，未由模型生成
```

**四个数字全是确定性计数，不含任何模型输出**，口径与 Web 复现台一致。这句话很重要——评委最容易问的就是"这些数字是不是模型编的"。

## 三、为此改了服务层（不只是 UI）

| 改动 | 原因 |
|---|---|
| `RecommendExplain` + `RecommendResult.explain` | 漏斗需要池大小、候选数、耗时这些页面拿不到的量 |
| **四条返回路径全部填充** | 空池 / 未配置 Key / 重排成功 / 重排异常，否则**降级时面板会显示上一次的旧数据**——这是最容易被戳穿的错误 |
| `rerankMs` 用实测 `Date.now()` | 不估算、不写死 |

## 四、两个实现细节

**① 页面没有把 explain 存成对象状态**，而是拆成 6 个原始字段。原因：`@State` 里放可空对象会在 `build()` 里到处判空，且对象深比较容易漏刷新——我在 C4 之后踩过一次，这次直接避开。

**② 修了 3 处"静默失败"的补丁**：我前几次的 `patch` 脚本用 `if (includes) replace` 静默跳过未命中的替换，导致 `stageLabel`/`pushEvent` 根本没写进去、编译却通过了（因为调用点也没有）。这次改成 `must()` / `mustRe()`，**未命中直接退出**。

## 五、验证到哪一步

| 项 | 结果 |
|---|---|
| 编译 | `BUILD SUCCESSFUL` |
| `verify.mjs` | 9 项全绿 |
| 文档 | 技术文档 3.5 节补了 F1/F6 口径；应用介绍同步 |
| PDF | 重出 **29 页**（≤30） |

**待真机确认三件事**（编译通过 ≠ 好看）：事件流的实际节奏、折叠开关是否顺手、漏斗在深色模式下的对比度。

## 六、下一步

顺序表现在是：

| 序 | 条目 |
|---|---|
| **1** | 🔵 **F-A 卡点整改**（三条 UI，来自 15 人任务测试原话） |
| 2 | F2 四类空态 + 三处骨架屏 |
| 3 | C5–C7 自控工具（最贵） |
| 4 | C9 对抗测试扩到 25 例 |
|

> （此处按长度截断，该轮 AI 文本共 3 段、1828 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `tools/_f1f6.cjs`
- `tools/_f1f6b.cjs`

**AI 的动作**（共 20 次工具调用，列出前 18 次）

- `pwsh` → Inspect RecommendResult and AI state
- `pwsh` → Find AI panel rendering and raw JSON
- `read` → `entry/src/main/ets/pages/Recommend.ets`
- `read` → `entry/src/main/ets/service/RecommendService.ets`
- `pwsh` → Inspect stage enum, RerankResult, handlers
- `pwsh` → Locate RecommendStage and result header
- `pwsh` → Add Explain data to result and service
- `pwsh` → Add page state and imports
- `pwsh` → Wire F1 event stream and compile
- `pwsh` → Switch explain to primitive state fields
- `pwsh` → Check applyExplain insertion
- `pwsh` → Inspect onStageChange and aiEvents usage
- `write` → `tools/_f1f6.cjs`
- `pwsh` → Apply F1/F6 rendering and compile
- `write` → `tools/_f1f6b.cjs`
- `pwsh` → Apply regex-based F1/F6 and compile
- `pwsh` → Verify render changes and find doc claims
- `pwsh` → Document F1/F6 and verify
- …… 其余 2 次（读取、检索、编译验证等）

---

### 第 14 轮 · 2026-12-06 19:03:22（约 2 分钟）

**我（开发者）**

```text
做F-A吧
```

**AI 的结论与建议**

F-A 三条都落在三问流程里。先定位第二问、第三问的页面与当前实现：

信息齐了（食材不参与硬过滤，只影响打分——所以"没选不会少推荐菜"是事实）。实施 F-A 六处改动：

F-A 六处改动编译通过。更新文档与清单：

F-A 完成并推送（`ae67756`）。**47 完成 / 19 待做**。

## 一、三条卡点的真实根源

我原以为那是三个独立的小文案问题，读了代码才发现**前两条是同一个根因**：

> `canProceed = timeSelect >= 0 && budgetSelect >= 0` —— **时间+预算都选了才能下一步**。

所以「没有忌口还用选吗」「不想花钱怎么办」不是选项难懂，而是**用户什么都不想选时，界面直接把他卡死**。

## 二、第二问的四处改动

| 改动 | 内容 |
|---|---|
| **预填默认值** | 时间 30 分钟、预算不限 → `canProceed = true`，一进页面就能继续 |
| **副标题改实话** | 「已按常见情况预填：30 分钟、预算不限 — 直接下一步即可」 |
| **忌口加说明** | 「没有忌口就留空，不用选」 |
| **新增跳过入口** | 「不确定？跳过这一步（按时间、预算都不限处理）」→ 传 `-1/-1` |

最后一条**没有加任何新逻辑**——服务层本来就把 `-1` 当作"无限制"（`time >= 0 ? TIME_LABELS[time] : '无限制'`）。所以跳过是真的跳过，不是假装跳过。

## 三、第三问的两处改动

用户原话「没有我需要的**菜品**啊」——他把"食材"听成了"菜品"。

| 改动 | 内容 |
|---|---|
| **标题重写** | 「只选食材（原料）—— 吃哪道菜由系统来挑」 |
| **佐料说明** | 「葱姜蒜、油盐酱醋也算食材，在「调味佐料」里：有就选，没有就空着」 |

## 四、一句话我特意去代码里查过才写

界面现在写着：**「不选调料不会少推荐菜，只会让'家里全都有'的判断少一层依据」**。

这句不是安慰话。我查了 `retrieveCandidates`：只有**忌口和预算**会 `continue`（硬过滤），食材只参与打分权重。所以不选调料的确只会让"食材匹配度"低一点、理由里多一句"再买葱姜"，**不会把菜排除**。

如果这句是假的，用户一验证就会拆穿——所以宁可写长一点，也不写一句自己没验证的话。

## 五、验证到哪一步

| 项 | 结果 |
|---|---|
| 编译 | `BUILD SUCCESSFUL` |
| `verify.mjs` | 9 项全绿 |
| 文档 | 技术文档 1.3 新增「已按卡点做的三条改造」表（**卡点原话 ↔ 改造 ↔ 依据**） |
| PDF | 重出 **29 页** |

**待你真机确认两点**：
1. 默认 30 分钟会不会让人感觉"系统擅自替我决定"（如果是，改成"10 分钟"更保守，或把默认值灰显）
2. 跳过入口的位置是否够显眼（我放在主按钮下方的浅色文字，可能被忽略）

## 六、一处工具坑（这轮踩了两次）

我的补丁脚本前几次用 `if (includes) replace` **静默跳过**未命中的替换——导致代码没写进去、编译却通过（因为调用点也没写）。这次改成 `must()`，未命中直接退出。

顺带发现**这个项目的 ArkTS 缩进是 2 空格**（struct 成员），我按 4 空格写的锚点连续失败两次。

## 七、顺序表现在的状态

| 序 | 条目 |
|---|---|
| **1** | **F2** 四类空态 + 三处骨架屏 |
| 2 | C5–C7 自控工具（最贵，

> （此处按长度截断，该轮 AI 文本共 4 段、1884 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `tools/_fa.cjs`
- `tools/_fa2.cjs`

**AI 的动作**（共 20 次工具调用，列出前 18 次）

- `pwsh` → List pages and find step markers
- `read` → `entry/src/main/ets/pages/StepTwo.ets`
- `read` → `entry/src/main/ets/pages/StepTwo.ets`
- `read` → `entry/src/main/ets/pages/StepTwo.ets`
- `pwsh` → Inspect canProceed and tap handlers
- `pwsh` → Inspect ingredient categories and StepThree
- `pwsh` → Read ingredient categories and StepThree custom entry
- `read` → `entry/src/main/ets/pages/StepThree.ets`
- `pwsh` → Check ingredient categories for seasoning
- `pwsh` → Find ingredient category definitions
- `pwsh` → List ingredient category names
- `pwsh` → Verify ingredients are not a hard filter
- `write` → `tools/_fa.cjs`
- `pwsh` → Apply F-A fixes and compile
- `pwsh` → Inspect exact indentation of isSelected
- `pwsh` → Fix indentation and re-apply F-A
- `write` → `tools/_fa2.cjs`
- `pwsh` → Apply corrected F-A patch and compile
- …… 其余 2 次（读取、检索、编译验证等）

---

### 第 15 轮 · 2026-12-06 19:10:44（约 5 分钟）

**我（开发者）**

```text
接着完成F2，F3，F4吧
```

**AI 的结论与建议**

F2/F3/F4 一起做。先审计现状：空态、加载态、按钮尺寸、图表配色各在哪：

实施 **F2**（三处骨架屏 + 三处引导动作 + 候选不足空态）：

缩进又不匹配（这个项目 UI 代码层级更深）。改用正则整块替换：

`换一批` 的位移动效**其实已经有了**（每次刷新重放 `translate + opacity` 交错入场）。所以 F4 只剩冰箱录入反馈，用更稳的锚点补上：

F2 + F4 通过。现在 **F3**——先审计图标/启动图与深色模式支持情况：

图标是**分层自适应图标**（橙色底 + 浅色碗筷），设计正确——幸好先看了图，没去"修"一个不存在的缺陷。现在做深色图表色板：

`#FF6B35` 也被替换到了**模块级的配色数组**里（那里不能用 `this`）。回滚后改成只替换 `canvas.*Style` 行：

F3 的深色色板通过。收尾：自检、勾选、提交：

F2 / F3 / F4 完成并推送（`3818e89`）。**50 完成 / 16 待做**。

## F2：骨架屏 + 空态出口

**三处菊花 → 骨架屏**（收藏 / 记录 / 冰箱）。理由：菊花只说"在转"，骨架屏告诉用户"很快会有几行卡片"。

**三处空态补出口**——这是真问题：

| 页面 | 原状 | 现在 |
|---|---|---|
| 收藏 | 只有「暂无收藏」一句话，**没有下一步** | +「去做一次推荐 →」（44vp） |
| 记录 | 只有「暂无决策记录」 | +「去做一次推荐 →」 |
| **Recommend** | `dishes.length === 0` 时**什么都不渲染 → 白屏** | 「换个口味方向」+「返回第一问」 |
| 冰箱 | 已有「添加冰箱」 | 未动 |

白屏那条最严重——用户会以为 **App 坏了**，而不是"条件太严"。

## F3：深色图表色板（真 bug）

`DietDashboard` 的 Canvas 有 **19 处硬编码颜色**。`Canvas.fillStyle` **不跟随 `$r('app.color.xxx')`** ——所以深色模式下是"深灰字压在深色底上"，图画得出来但看不清。

修法：新增 `ChartPalette` 浅/深两套，用 `resourceManager.getConfigurationSync().colorMode` 判断。

**但品牌系列色 `CHART_COLORS` 我刻意没让它跟随主题**——数据可视化里同一类别的颜色必须稳定，否则用户切一次主题就得重新学习配色。

## F4：录入反馈动效

添加食材成功后：**1 → 1.12 → 1 的缩放脉冲** + 「✓ 已加入：xx」条。

选脉冲条而不是 toast——**toast 会盖住输入框**，连续录入时很烦。

**「换一批」位移核查后确认已存在**：卡片本来就有 `translate(40 + index*20) + opacity` 交错入场，且每次刷新重放。核查后未新增，避免同一效果实现两遍。

## 两次踩坑（都记进 commit 了）

1. **`'#FF6B35'` 全量替换把模块级 `CHART_COLORS` 数组也改了**——那里不能用 `this.palette`，直接编译崩。回滚后改成只替换 `canvas.fillStyle/strokeStyle` 行。
2. **色板检测第一版用 `ctx.config.colorMode`**——本 SDK 的 `Context` 没有 `config` 属性。改用 `resourceManager.getConfigurationSync()`。

## 未做的三项（如实说）

| 子项 | 状态

> （此处按长度截断，该轮 AI 文本共 9 段、2417 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（11 个）

- `tools/_f2.cjs`
- `tools/_f2b.cjs`
- `tools/_f2c.cjs`
- `tools/_f2d.cjs`
- `tools/_f24.cjs`
- `tools/_f4.cjs`
- `tools/_f4b.cjs`
- `tools/_dedupe.cjs`
- `tools/_f3.cjs`
- `tools/_f3b.cjs`
- `tools/_f3c.cjs`

**AI 的动作**（共 41 次工具调用，列出前 18 次）

- `pwsh` → Audit empty states, spinners, sizes, colors
- `pwsh` → Read Favorites and DecisionRecords empty states
- `pwsh` → Read FridgePage empty state and Recommend empty handling
- `pwsh` → Read Recommend empty state and FridgePage action
- `pwsh` → Read Recommend empty state region
- `write` → `tools/_f2.cjs`
- `pwsh` → Apply F2 skeletons and empty-state actions
- `write` → `tools/_f2b.cjs`
- `pwsh` → Apply F2 via regex and compile
- `pwsh` → Inspect FridgePage loading block exactly
- `write` → `tools/_f2c.cjs`
- `pwsh` → Apply FridgePage skeleton and empty-state actions
- `write` → `tools/_f2d.cjs`
- `pwsh` → Insert empty-state buttons and compile
- `pwsh` → Inspect Recommend loading/list structure
- `pwsh` → Find dishes list rendering anchor
- `write` → `tools/_f24.cjs`
- `pwsh` → Apply F2 empty state and F4 pulse scaffolding
- …… 其余 23 次（读取、检索、编译验证等）

---

### 第 16 轮 · 2026-12-06 19:21:00（约 4 分钟）

**我（开发者）**

```text
继续完成C5–C7吧
```

**AI 的结论与建议**

C5–C7 是最大一项。先确认可复用的服务接口（冰箱 / 历史记录），避免凭空写工具：

API 齐了。写工具层（C5）与编排器（C6）：

工具层通过。C7 需要把轨迹接到页面，先在服务层加一个薄封装（避免页面拼类型）：

C5–C7 全部接线完成。补纯函数测试（不改数据依赖的部分）：

**PDF 31 页超限了（红线 30 页）**。必须现在解决——收紧版面：

30 页正好卡线，没有余量。再省一页（摘要不单独起页）：

C5–C7 完成并推送（`671b9cc`）。**53 完成 / 13 待做**。

## 一、C5：五个确定性工具

| 工具 | 输出（可直接上屏） | 类型 |
|---|---|---|
| `dish.search` | "筛出 12 道候选菜" | 纯函数 |
| `fridge.read` | "已读取 1 个冰箱、共 3 样食材" | 读库 |
| `cost.compare` | "自己做共 ¥21，点外卖 ¥54，可省 ¥33" | 纯函数 |
| `shopping.list` | "只差番茄、葱" | 纯函数 |
| `history.query` | "最近 5 次里家常清淡出现 3 次" | 读库 |

## 二、C6：编排 + 兜底

**顺序由结构决定，不由模型决定**：

```
dish.search（恒跑）→ 有食材才 fridge.read → 有候选才 cost.compare + shopping.list → history.query（恒跑）
```

每步产出 `{tool, ok, ms, detail}`。抛异常**不中断**，改用本地规则算一遍并标 `ok:false`；任一步失败 → 整体 `degraded` 并上屏。

## 三、一个刻意的取舍（要跟你说清楚）

**我没有做模型的 function calling。** 编排是确定性的。

三个理由（已写进技术文档 3.6）：

1. 第二层的职责就是确定性求解。让模型决定"要不要查冰箱"，等于把完整性交给一个**会跳步且不报错**的组件；
2. 五个工具的顺序**由结构决定**（先有候选才谈成本），不是语义判断；
3. 模型的增量在"理由言之有物"（0.975 vs 0.100），不在"决定流程"。

如果评委的预期是"让模型自己挑工具"，这是**故意不做**，理由可以正面回答。我在文档里也留了一句：若确实需要，可以加"工具建议"通道，但仍要受同一道闸门约束。

## 四、C7：轨迹上屏

```
🧰 工具调用                      全部成功
✓ dish.search    筛出 12 道候选菜            3ms
✓ fridge.read    已读取 1 个冰箱、共 3 样     18ms
✓ cost.compare   可省 ¥33                    1ms
✓ shopping.list  只差番茄、葱                0ms
✓ history.query  最近 5 次家常清淡出现 3 次   6ms
```

同时并入 F1 的人话事件流（⑤ 前缀）。

## 五、一个容易误判的边界

`fridge.read` 读到**"冰箱列表为空"返回 `ok: true`**——"你还没登记冰箱"是**有效结论**，不是工具故障。如果返回 false，会把这种情况误报成"部分降级"，用户会以为系统坏了。

## 六、期间撞了一次红线：PDF 31 页 > 30 页

加完 3.6 立刻重出 PDF，发现 **31 页**。处理过程：

| 措施 | 结果 |
|---|---|
| 行距 1.35→1.30、段后 4→3pt

> （此处按长度截断，该轮 AI 文本共 7 段、2445 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（8 个）

- `entry/src/main/ets/service/ToolRegistry.ets`
- `entry/src/main/ets/service/ToolOrchestrator.ets`
- `tools/_c7a.cjs`
- `tools/_c7b.cjs`
- `tools/_c7c.cjs`
- `tools/_c7d.cjs`
- `tools/_c5fix.cjs`
- `entry/src/test/ToolUnit.test.ets`

**AI 的动作**（共 32 次工具调用，列出前 18 次）

- `pwsh` → Inspect DbService and FridgeState APIs
- `pwsh` → List DbService methods and usage
- `write` → `entry/src/main/ets/service/ToolRegistry.ets`
- `write` → `entry/src/main/ets/service/ToolOrchestrator.ets`
- `pwsh` → Compile tool layer
- `write` → `tools/_c7a.cjs`
- `pwsh` → Add runToolPass and compile
- `write` → `tools/_c7b.cjs`
- `pwsh` → Wire C7 trace UI and compile
- `write` → `tools/_c7c.cjs`
- `pwsh` → Complete C7 wiring and compile
- `pwsh` → Locate exact applyExplain context
- `write` → `tools/_c7d.cjs`
- `pwsh` → Finish C7 wiring and compile
- `write` → `tools/_c5fix.cjs`
- `pwsh` → Apply tool context guards and compile
- `write` → `entry/src/test/ToolUnit.test.ets`
- `pwsh` → Register tool tests and check counts
- …… 其余 14 次（读取、检索、编译验证等）

---

### 第 17 轮 · 2026-12-06 19:26:14（约 13 分钟）

**我（开发者）**

```text
完成一下C9吧
```

**AI 的结论与建议**

C9 做对抗测试。先看现有设备侧测试的数据构造方式（沿用同一套形状，避免重复造轮子）：

测试文件不参与 debug 构建，所以做一次静态自检（并去掉 ArkTS 忌讳的行内对象字面量）：

PDF 挂起的根因找到了：**表格中间的空行让 `build-doc.py` 死循环**。先修工具本身（会挂起的工具比报错的工具更糟）：

C9 完成并推送（`104bc9d`）。**54 完成 / 12 待做**。**C 组全清。**

## 一、31 个对抗用例，分四组

| 组 | 覆盖 |
|---|---|
| **C9-1 空与噪声** | 空串 / 纯空白 / 散文 / 截断 JSON / 顶层数组 / 缺 `items` / `items` 非数组 / **60KB 垃圾** |
| **C9-2 提取器** | 未闭合围栏 / 前后解释文字 / 理由含花括号 / 转义引号 / 外层嵌套 / BOM / 损坏 UTF-8 |
| **C9-3 内容** | 三条同名 / 幻觉菜名 / 前导空格 / 全角空格句号 / **200 字理由** / 换行 / 缺 reason / 缺 name / score 字符串 / score 999 / 只给 2 条 / 给 5 条 / **忌口硬塞辣菜** |
| **C9-4 澄清契约** | 三个重复选项 / 空选项 / 问题句含控制字符 |

## 二、断言只写不变式（这是关键设计）

每条用例断言的是**必须永远成立的东西**：

```
① 不抛异常      ② 条数 ≤ 3      ③ 菜名 ∈ 候选（无幻觉）
④ 理由 ≤ 40 字   ⑤ 不重复        ⑥ 忌口安全
```

**不写"具体返回了什么"**。这样闸门实现细节变了用例仍有效；而一旦漏了幻觉或超长理由，一定会红。

用例总数：本地 **32 → 63**（9 数据 + 10 约束 + 6 管道 + 7 工具 + 31 对抗），设备 11，合计 **74**。

## 三、顺带撞出并修掉一个工具的死循环

**现象**：我在测试表中间插了一行引用，`build-doc.py` **挂死**——不报错、不出文件，进程卡住几分钟，最后是我手动 kill 的。

**这比报错难查得多**：报错有堆栈，挂死只有等待。

**根因**（读代码找到的）：段落分支的 break 条件包含 `s.startswith('|')`，而"孤立的表格行"（前一行不是分隔行，进不了表格分支）会立刻命中 break，导致 `i` 不前进 → 死循环。

**修法**：段落分支保证每次迭代至少吃掉一行。

**验证**：造了个"表格中间夹空行"的坏样例——

| | 结果 |
|---|---|
| 加固前 | 挂死（被我 kill） |
| 加固后 | **0.2 秒正常出文件** |

## 四、这次事故的完整链路

```
我在测试表里插了一行引用
  → 表格被切开
    → build-doc 死循环
      → DOCX/PDF 构建挂起
        → 我以为是 LibreOffice 卡了，杀掉重试仍挂
          → 单独计时跑 DOCX，0.8 秒发现是建文档阶段
            → 读 parse() 找到根因
              → 加固 + 坏样例验证
```

**如果没有给命令加超时，这个坑会一直潜伏到提交前。** 页数那位也一样——31 页那次是加完立刻重出才发现的。

## 五、PDF 状态

**28 页**（上限 30，余量 2）。技术文档附录补了 4 行测试表 + 断言策略说明。

## 六、剩下的 12 项

| 序 | 条目 | 量级 |
|---|---|---

> （此处按长度截断，该轮 AI 文本共 4 段、2055 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `entry/src/test/AdversarialUnit.test.ets`
- `tools/_fixquote.cjs`

**AI 的动作**（共 26 次工具调用，列出前 18 次）

- `pwsh` → Inspect existing AI pipeline tests
- `pwsh` → Read candidate and conditions construction
- `pwsh` → Read candidate builder
- `pwsh` → Find candidates fixture and interface
- `write` → `entry/src/test/AdversarialUnit.test.ets`
- `pwsh` → Register adversarial suite and check counts
- `pwsh` → Update counts and compile
- `pwsh` → Refactor inline literals and statically verify imports
- `pwsh` → Find test file table in docs
- `pwsh` → Document adversarial suite and regenerate PDF
- `job_output`
- `job_output`
- `job_kill`
- `pwsh` → Kill stuck LibreOffice and check outputs
- `pwsh` → Rebuild DOCX alone with timing
- `job_kill`
- `pwsh` → Inspect the inserted block position
- `write` → `tools/_fixquote.cjs`
- …… 其余 8 次（读取、检索、编译验证等）

---

### 第 18 轮 · 2026-12-06 19:40:32（约 4 分钟）

**我（开发者）**

```text
做D5–D7吧
```

**AI 的结论与建议**

D5–D7 里 **D6 涉及营养数据真实性**，我不能凭记忆编。先核实成分表基准值：

搜索没给出可核实的数值（只有文档列表）。**我不编营养数字**——D6 只做数据通路与标注，基准值留空并明确标注。先写 D7 的角标组件与 D6 的骨架：

D5–D7 完成并推送（`33892ad`）。**57 完成 / 9 待做**。**D 组全清。**

## 一、D7 来源角标（统一组件）

`DataSourceTag.ets` —— 四类来源统一成"小圆点 + 短文案 + 配色"，**一处定义、四处复用**：

| 来源 | 用在哪里 |
|---|---|
| 估算值（灰） | 推荐卡成本、详情页成本 |
| 通用做法（黄） | 烹饪步骤 |
| 食物成分表（蓝） | 营养 |
| **来自你的 N 次记录**（绿） | 用户回填过的成本/耗时 |

不用 emoji：不同设备字形差异大，且与品牌色不搭。

## 二、D5 真实数据回流

- 新表 `dish_actual`（`dishName` 主键 / `cookCost` / `cookMinutes` / `samples`）
- 详情页新增回填区：「实际花了多少元」「实际用了多少分钟」→ 多次回填**取加权平均**
- 推荐侧 `applyUserActuals` **一次批量读全表**后覆盖成本与耗时

**三条约束写进代码注释了**：
1. 只覆盖成本与耗时，**不动理由**（理由说的是"为什么选它"，与花多少钱无关）
2. 批量读表，不在循环里逐道查库
3. 覆盖后**必须**置 `cookCostFromUser`，否则用户真实数据会混进"估算值"——**那等于骗人**

## 三、D6：我主动降级了这一项

搜索没能拿到可核实的《中国食物成分表》取值——返回的全是文档聚合页，没有具体数值。

**我没有编数字。** 填一个"记忆里的数字"会让"食物成分表"这个标签变成谎言，**比不填更糟**。

所以只落了**数据通路**：

```
食材级基准表（空）→ 菜品级按配比合成 → 角标自动切换
```

将来把核实过的食材值填进 `INGREDIENT_BASELINE`，角标会自动从"估算值"变成"食物成分表"，**页面代码一行都不用改**。

菜品级最多只能标到"按成分表估算"——因为配比本身是估算，这一点写进了代码注释。

**界面上的诚实文案**（现在就在显示）：

> 按常见家常菜单份估算，未逐道核对《中国食物成分表》；需要精确值时请以食物秤与成分表自查

这段话不讨喜，但它让"估算"两个字是可信的。

## 四、过程里的两个失误

**① 我一度把 `fromAiDish` 改坏了**：正则替换把 `return new Dish(...)` 改成了 `const dish = new Dish(...)`，却没插进 `return dish` —— 编译立刻报"必须返回值"。已改为按行号 + 花括号配平插入。

**② 文档补丁的模板字符串被反引号截断**（`INGREDIENT_BASELINE` 用了反引号），脚本直接语法错误、文档没改。改用字符串数组拼接后才成功。

## 五、验证

| 项 | 结果 |
|---|---|
| 编译 | `BUILD SUCCESSFUL` |
| `verify.mjs` | 9 项全绿 |
| PDF | **29 页**（≤30，余量 1） |
| 技术文档 | 新增 3.7「数据来源与真实数据回流」，含四类来源对照表 + D6 留空原因 |

**局限（已写进清单）**：`dish_actual` 的读写属设备侧，本地单测覆盖不到；回填输入的校验只做到"非负/正整数"，未做异常金额的友好提示。

## 六、只

> （此处按长度截断，该轮 AI 文本共 3 段、1979 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（10 个）

- `entry/src/main/ets/service/DataSourceTag.ets`
- `entry/src/main/ets/service/NutritionBaseline.ets`
- `tools/_d5db.cjs`
- `tools/_d5wire.cjs`
- `tools/_d567ui.cjs`
- `tools/_d7card.cjs`
- `tools/_d7b.cjs`
- `tools/_d7c.cjs`
- `tools/_fixdish.cjs`
- `tools/_doc37.cjs`

**AI 的动作**（共 33 次工具调用，列出前 18 次）

- `web_search`（检索赛事/文档资料）
- `write` → `entry/src/main/ets/service/DataSourceTag.ets`
- `write` → `entry/src/main/ets/service/NutritionBaseline.ets`
- `pwsh` → Inspect DbService schema and CRUD style
- `pwsh` → Read table constants and a create-table example
- `write` → `tools/_d5db.cjs`
- `pwsh` → Add D5 DB layer and compile
- `pwsh` → Inspect DishDetail and AiDish construction
- `write` → `tools/_d5wire.cjs`
- `pwsh` → Apply D5 wiring and locate return points
- `pwsh` → Apply user actuals at return points and compile
- `read` → `entry/src/main/ets/pages/DishDetail.ets`
- `read` → `entry/src/main/ets/pages/DishDetail.ets`
- `write` → `tools/_d567ui.cjs`
- `pwsh` → Apply D5/D6/D7 UI and compile
- `pwsh` → Add common import and compile
- `pwsh` → Find cost display in recommend cards
- `pwsh` → Locate Dish class and cost row
- …… 其余 15 次（读取、检索、编译验证等）

---

### 第 19 轮 · 2026-12-06 19:45:35（约 4 分钟）

**我（开发者）**

```text
那先把 E5/E6完成
```

**AI 的结论与建议**

E5/E6 都是跨页重构。先看现有返回栏的几种形态（决定组件怎么设计）：

E6 的 13 处返回栏结构相近。先做**空跑分析**，看清哪些能机械替换、哪些有页面特有内容：

13 处里 **7 处是同构的"返回 + 标题"**，4 处有页面特有内容（全部删除 / 步骤指示），2 处不是返回栏。先抽组件并替换这 7 处：

替换后残留了原 `Row()` 的链式修饰符（`.width/.padding/.alignItems` 挂到了组件上）。清理掉：

E6 六处已统一。现在 **E5**（`Scroll+ForEach` → `List+LazyForEach`），先看收藏页列表结构：

文档的「已知局限」里这两条现在**过时了**（写着"未虚拟化/未抽组件"），必须同步：

PDF 又到 30 页（我改的表格行太长换行了）。缩短文案：

30 页仍在限制内（≤30）。收尾提交：

E5 / E6 完成并推送（`496eb92`）。**59 完成 / 7 待做**。**E 组全清。**

## 一、E5 长列表虚拟化

新增 `model/BasicDataSource.ets`（最小 `IDataSource`：`totalCount` / `getData` / `reload` / 监听器）。

**收藏页 + 决策记录页**：`Scroll + ForEach` → `List + LazyForEach`。

> `ForEach` 会一次性构建全部卡片节点——屏上只显示 6 个，却建 200 个。`LazyForEach` 只建可见项。

**覆盖 2/3 页。** 冰箱页没改，理由见下。

## 二、E6 返回栏抽组件

新增 `components/PageHeader.ets`（44vp 触控区、标题**真居中**——右侧留白与左箭头等宽）。

替换 6 个同构页面：AI 设置 / 饮食统计 / 我的 / 个人资料 / 购物清单 / 冰箱编辑，**删掉约 128 行样板**。

**覆盖 6/13 处。**

## 三、为什么只做了一半（这是判断，不是偷懒）

**冰箱页不能直接换 `List`**：它是"冰箱切换 + 选中态 + 底部添加按钮"的复合结构，换掉会打乱嵌套滚动与选中态定位。**需要真机做视觉回归才能确认没坏——本机无设备，我不敢盲改。**

**其余 7 处返回栏不是"返回 + 标题"这一类**：

| 类型 | 数量 | 为什么保留 |
|---|---|---|
| 含页面特有内容 | 4 | 收藏/记录的「全部删除」是**危险操作**，位置与确认流程必须差异对待；第二/三问是三问**进度指示器** |
| 本身不是返回栏 | 2 | 推荐页是「换一批」操作条；冰箱页是复合栏 |
| 复合栏 | 1 | 同上 |

**强行统一会把这些差异抹平，反而降低可用性。** "抽了组件"不等于"到处都用它"。

## 四、顺手修了文档里两条**已经不准确**的局限

技术文档和 README 的「已知局限」原来写着：

> 长列表未虚拟化… / 页面布局样板未抽组件…

这两条**现在不成立了**。已改成真实覆盖度 + 未做原因。

**局限写错方向同样不可信**——一条"我们还没做"如果已经做了，会让人觉得整份文档没在维护。

## 五、PDF：30 页，卡在上限

为了压回 1 页做了三件事：3.7 的表格转段落、二级标题 17→16、三级标题间距收紧。

**30 页正好等于上限 ≤30，余量为 0。** 后续若再加内容，必须先压版面或删内容——这条已写进清单。

## 六、只剩 7 项，代码类只剩 1 项

| 序 | 条目 | 谁做 |
|---|---|---|
| **1** | **A10**

> （此处按长度截断，该轮 AI 文本共 9 段、2035 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（9 个）

- `tools/_e6scan.cjs`
- `entry/src/main/ets/components/PageHeader.ets`
- `tools/_e6apply.cjs`
- `tools/_e6fix.cjs`
- `entry/src/main/ets/model/BasicDataSource.ets`
- `tools/_e5.cjs`
- `tools/_e5b.cjs`
- `tools/_e5c.cjs`
- `tools/_e56doc.cjs`

**AI 的动作**（共 26 次工具调用，列出前 18 次）

- `pwsh` → Inspect page header variants
- `pwsh` → Count back() calls and inspect Favorites header
- `write` → `tools/_e6scan.cjs`
- `pwsh` → Dry-run header analysis
- `write` → `entry/src/main/ets/components/PageHeader.ets`
- `write` → `tools/_e6apply.cjs`
- `pwsh` → Apply PageHeader to six pages and compile
- `write` → `tools/_e6fix.cjs`
- `pwsh` → Clean orphaned modifiers and compile
- `pwsh` → Inspect Favorites list structure
- `write` → `entry/src/main/ets/model/BasicDataSource.ets`
- `pwsh` → Find assignment points and records list structure
- `write` → `tools/_e5.cjs`
- `pwsh` → Convert two lists to LazyForEach and compile
- `write` → `tools/_e5b.cjs`
- `pwsh` → Apply E5 to both pages and compile
- `write` → `tools/_e5c.cjs`
- `pwsh` → Complete E5 conversions and compile
- …… 其余 8 次（读取、检索、编译验证等）

---

### 第 20 轮 · 2026-12-06 19:49:55（约 5 分钟）

**我（开发者）**

```text
E8也做了吧
```

**AI 的结论与建议**

E8 要求三目标 0 error 0 warning。先量一遍现状——把三类告警全部抓出来：

**重要发现：之前"只有 1 个告警"是错的**——增量编译复用了缓存，arkts 告警没重放。真实是 **30 条**。先恢复配置，再拿完整告警文本：

这 29 条**全是同一条规则**：`Function may throw exceptions`（调用可能抛异常的 API 时必须有 try/catch）。其中 26 条在 DbService —— **是我加 D5 那三个方法时漏了 try/catch**。逐处修：

改用更安全的做法：**用花括号配平给三个方法整体套 try/catch**，不做多行重排：

26 条已清。剩 3 条同类问题（`pushUrl` / `showToast` 也可能抛异常）：

debug 只剩签名告警（仓库刻意不含证书）。再验另外两个目标：

ohosTest 多一条**资源冲突**告警（`start_window_background` 重复声明），这个能修：

**文档里有 3 处写着"0 error 0 warning"——而我今天才发现实际有 30 条告警**（增量编译把告警藏了）。必须按实测改写：

E8 完成并推送（`a0ca699`）。**60 完成 / 6 待做**。**E 组全清。**

## 一、先说最重要的：我差点误判

第一次跑 debug 构建，我只数到 **1 条告警**，差点据此判定"E8 基本达标"。

做了 `hvigor clean` + 全量构建后——**真实告警是 30 条**。

> **增量编译复用了缓存，arkts 编译器根本没重新检查那些文件。**
> 任何"0 告警"的结论，必须用 **clean build** 得出。

这是今天第二个"工具把问题藏起来"的案例（第一个是 `build-doc.py` 死循环）。

## 二、29 条代码级告警全部修掉

全是同一条规则 `Function may throw exceptions`：

| 位置 | 条数 | 原因 | 修法 |
|---|---|---|---|
| `DbService` 的 3 个 D5 方法 | **26** | **我加 D5 时漏了 try/catch**——rdb 的 insert/update/query 都标了 `@throws` | 整体包 try/catch，失败记 `Logger.warn` + 返回安全默认值 |
| `StepTwo.goNext` | 1 | `pushUrl` 可能抛（路由不存在/栈满） | try/catch + 降级 toast |
| `DishDetail` | 2 | `showToast` 可能抛（无 UI 上下文） | 抽 `toast()` 封装内部收口 |

**26 条里有 26 条是我自己的回归**——D5 那两个提交当时如果 clean build 过，就不会留到现在。

## 三、剩两处提示，我选择不修

| 提示 | 为什么不修 |
|---|---|
| `No signingConfig found` | 仓库**刻意不含证书与口令**。本地产签名包用 `scripts/build-signed.mjs` 注入后即消失。**为消一条告警把证书塞进仓库，是本末倒置** |
| `start_window_background conflict`（仅 ohosTest） | 浅/深色各声明了启动背景色（#FFFFFF / #000000）。删掉深色声明能消警，但**深色模式启动页会闪白** |

## 四、三目标实测

| 目标 | error | warning |
|---|---|---|
| debug |

> （此处按长度截断，该轮 AI 文本共 9 段、2444 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（5 个）

- `tools/_e8db1.cjs`
- `tools/_e8db.cjs`
- `tools/_e8ui.cjs`
- `tools/_fixclose.cjs`
- `tools/_e8doc.cjs`

**AI 的动作**（共 31 次工具调用，列出前 18 次）

- `pwsh` → Capture debug build warnings and TODO markers
- `pwsh` → Inspect build profile signing config
- `pwsh` → Find signingConfig warning trigger in hvigor
- `pwsh` → Read warning trigger context
- `pwsh` → Experiment removing empty signingConfigs
- `pwsh` → Clean build and capture full warning text
- `pwsh` → Extract warning messages and rule codes
- `pwsh` → Inspect warning lines
- `write` → `tools/_e8db1.cjs`
- `write` → `tools/_e8db.cjs`
- `pwsh` → Wrap DB methods in try/catch and inspect
- `pwsh` → Wrap methods with correct signature match
- `pwsh` → Restore and insert try after multi-line signature
- `pwsh` → Use paren counting to find signature end
- `pwsh` → Wrap remaining methods and recheck warnings
- `write` → `tools/_e8ui.cjs`
- `pwsh` → Apply UI try/catch and recheck warnings
- `pwsh` → Inspect DbService structural damage
- …… 其余 13 次（读取、检索、编译验证等）

---

### 第 21 轮 · 2026-12-06 19:55:39（约 1 分钟）

**我（开发者）**

```text
完成一下A10吧
```

**AI 的结论与建议**

A10 要把评测结果做成**一页 16:9 可读的图**。先从归档结果里取准确数字（不凭记忆）：

数字齐了（取自 `2026-12-05-run3-fixed-3rep.md`）。生成 16:9 一页图：

版式有两处问题：**表格最后一列被右侧卡片压住**，且下半页大面积空白。重排布局并补上"四个配对检验"与三个大字结论：

`判定`列用了等宽字体（Consola 无中文字形）→ 渲染成方块。修掉：

图已清晰可读。挂到 README 并提交：

提交成功了，但勾选脚本语法错了（模板字符串没闭合）。重做勾选：

A10 完成（`50a3cc0`）。**61 完成 / 5 待做——代码类工作全部结束。**

## 一、产物

`docs/eval-matrix-16x9.png`（1920×1080，239 KB）+ 生成脚本 `tools/build-eval-poster.py`（可复跑）。

![评测结果一页图](docs/eval-matrix-16x9.png)

## 二、图上四块内容

| 块 | 内容 | 来源 |
|---|---|---|
| **主表** | 三方案 × 8 指标（recall / 覆盖率 / 至少命中 1 / 形态数 / 违反率 / 幻觉率 / P50） | run3 三轮 |
| **配对检验** | 4 组对比 + 胜负 + p 值 + 判定 | run3 |
| **三个大字** | 48.1%→0.0% / 0.008→0.133 / 0.100→0.975 | 前两个 run3、第三个 a7 |
| **右侧三卡** | 命中率无优势 / 幻觉压到 0 / 可解释性是增量 | — |

**两块数字来自不同批次，图上分别标了来源**——混标会误导，这是刻意分开的。

## 三、为什么做成独立图而不是塞进 PDF

1. **PDF 已 30 页顶格**，塞不进去；
2. 视频里 16:9 整页图可全屏、不用缩放、不用翻页；
3. 评委手机上开 PDF 时宽表格要**横向拖动**，图不用。

## 四、排版踩的两个坑（都修了）

**① 第一版表格被卡片压住**：8 列总宽 1650，而右侧卡片从 x=1364 开始——最后一列 `P50 延迟` 完全看不见。缩到 1260、卡片右移后解决。

**② `判定`列渲染成方块**：我给它用了等宽字体 Consola，**它没有中文字形**，整列全是 tofu。改成"数值列等宽、中文列雅黑"。

## 五、现在的状态

| 组 | 状态 |
|---|---|
| X / A / B / C / D / E / F | ✅ **全完成** |
| G | 6/9（G1/G3/G4/G5/G6 ✅；G2 待定、G7/G8/G9 是提交动作） |

**剩余 5 项全是你的操作或一次性决定**：

| 项 | 内容 | 谁 |
|---|---|---|
| **1** | 🔴 **个人审查**（2–3 小时全流程走查 → 改代码 → 回归） | **你** |
| 2 | 🔒 代码冻结 + tag | 你 |
| 3 | B5 复核（附件下载 + 链接） | 我配合 |
| 4 | **F5 截图重拍 8 张** | 你 |
| 5 | **G7 视频 / G8 申报书 / G9 自检** | 你 |
| — | G2（commit 轮次标记）—— 可选，没做 | 你定 |

## 六、给你的建议：现在就跑一次验证

代码冻结之前，**建议你亲手跑一遍**这三条，确认我报的状态和你在本机看到的一致：

```cmd
cd /d D:\Work\chuanzhibei-working\DongChi_V2.event_czb
node script

> （此处按长度截断，该轮 AI 文本共 7 段、1811 字；完整原文见 DSH 会话日志）

**本轮落盘的文件**（2 个）

- `tools/build-eval-poster.py`
- `tools/_tick-a10.cjs`

**AI 的动作**（共 13 次工具调用，列出前 13 次）

- `pwsh` → Extract three-arm numbers from archived results
- `write` → `tools/build-eval-poster.py`
- `pwsh` → Generate evaluation poster
- `read_image`
- `write` → `tools/build-eval-poster.py`
- `pwsh` → Regenerate poster with fixed layout
- `read_image`
- `pwsh` → Use CJK font for verdict column
- `read_image`
- `pwsh` → Link poster in README and verify
- `pwsh` → Tick A10, commit and push
- `write` → `tools/_tick-a10.cjs`
- `pwsh` → Apply A10 tick and list remaining items

---
