# 单词本（WordPal）产品设计文档

日期：2026-12-08
状态：已经用户逐段确认
应用名：暂定「单词本 / WordPal」，正式名可后续调整
平台：macOS 14+（MVP），iOS（二期）

## 1. 产品定位

面向英文阅读场景（文档 / 浏览器 / PDF）的 macOS 桌面生词本：全局快捷键快速存词（支持整句语境提取），基于间隔重复算法在合适时机通过桌面伙伴 + 浮动面板提醒复习，帮助用户以"认词"为目标记住生词。

目标用户：英文阅读者（后端开发者等），英语 → 中文释义方向。
记忆目标：**认词**（看到英文想起中文意思），不要求拼写与运用。

### 核心体验闭环

遇到生词 → ⌃⌥W 唤起输入面板 → 粘贴词/整句 → LLM 解析 → 勾选入库 → FSRS 安排复习 → 到期时伙伴冒角标 / 非全屏自动弹窗 → 闪卡三键自评 → 间隔指数拉长 → 毕业冷藏。

## 2. 记忆模型（核心）

### 算法

- **FSRS**（开源 Swift 实现 swift-fsrs），不自研算法。
- 目标记忆保持率默认 **90%**，设置可调。
- 相比 SM-2 / 固定艾宾浩斯曲线，同等保持率下复习量少约 20~30%。

### 三键自评 → 调度

| 按键 | FSRS 评分 | 语义 | 下次出现（大致） |
|---|---|---|---|
| 不认识 | Again(1) | 完全没印象 | 几分钟内再弹，直到有印象 |
| 模糊 | Hard(2) | 想了半天 / 差点忘 | 当天晚些，间隔缓慢拉长 |
| 认识 | Good(3) | 看到即想起 | 约 1 天 → 3 天 → 1 周 → 2 周 → 1 月… |

间隔由 FSRS 按每个词的历史反馈自适应计算，上表仅为初始量级示意。

### 毕业机制（"记住了"的判定）

- 条件：当前计算间隔 **≥ 21 天** 且 **最近连续 3 次"认识"**。
- 毕业词标记"已掌握"，不再主动弹窗；进入冷藏池，约 **90 天**后抽查一次防遗忘。
- 用户可在词库手动归档 / 重置进度。

### 防雪崩保护

- 每日新词上限默认 **15**（可调），超出进入"待学队列"次日再学。
- 每次弹窗最多 **5 词**（可调），到期多则分批。
- **Leech 标记**：同一词累计 4 次"不认识"→ 标记难词，弹窗提示换记忆方式（看原句语境 / 词根拆解），伙伴播放 failed 共情动画。

## 3. 存词交互

### 触发与输入面板

- 全局快捷键默认 **⌃⌥W**（可配置），任何应用内按下 → 屏幕中上方弹出输入面板（Spotlight 风格，自动聚焦）。
- **剪贴板预填**：按下快捷键时剪贴板为英文文本则自动填入（可关闭）。
- 输入一个词或一整句 → 回车提交；ESC 取消。

### LLM 解析与确认

- **整句**：LLM 挑出句中偏难词（默认 CEFR B2 以上 / 低频词），每个候选返回：音标、词性、**句中语境义**、通用释义。面板列出候选词，默认全选，用户勾选确认后入库。
- **单词**：返回音标、词性、释义、一个例句，确认即存。
- **原句保留**：每个词带出处句子，复习时可展开，作为认词语境线索。

### LLM 接入

- OpenAI 兼容接口：设置页配置 base URL / API key / model（DeepSeek、通义、OpenAI 等均可），带"测试连接"按钮。
- key 存系统 Keychain。
- 结构化 JSON 输出；prompt 模板内置于 WordKit。

### 兜底与边界

- 断网 / API 失败不阻塞：词先存下，释义标"待补全"，恢复后自动补。
- 重复词：提示"已在生词本，当前进度第 N 轮"，可选"重置进度重新学"。
- 隐私：只发送用户主动提交的词/句，无后台屏幕内容读取。

## 4. 复习调度 + 弹窗 + 桌面伙伴

### 调度器

- 每 60 秒本地检查到期词（纯本地计算）。
- 到期后按提醒模式行动。

### 不打扰检测（本地 API，无需额外授权）

- 全屏检测：当前 Space 存在覆盖全屏的窗口（CGWindowList 窗口 bounds 判断）→ 暂缓。
- 系统专注模式开启 → 暂缓（读取系统 DND 断言，尽力检测）。屏幕共享无可靠公开 API，MVP 以全屏 + 专注检测为准，共享检测二期完善。
- 暂缓的词不丢失，回到普通桌面后补上。

### 三档提醒模式（设置可切换）

1. **伙伴 + 非全屏自动弹窗**（默认）：到期即弹；全屏/共享时暂缓且伙伴隐身，回到桌面后补弹。
2. **仅伙伴提醒**：只冒角标，点伙伴才开始。
3. **仅菜单栏**：关闭伙伴，到期走系统通知。

### 复习面板

- 屏幕中上方浮动 NSPanel，**不抢焦点**（non-activating）。
- 正面：单词 + 音标，心里想意思；翻面：词性 + 语境义 + 原句（生词高亮）。
- 键盘：空格翻面、1/2/3 自评、Esc 顺延 30 分钟。
- 60 秒无操作自动收起顺延；进度条显示本轮进度（第 x / N 个）。

### 桌面伙伴

- 无边框透明 NSPanel，常驻顶层、加入所有 Space、不抢焦点。
- 默认屏幕左侧，可拖拽并记住位置。
- 到期 = 头顶气泡角标（剩余词数）+ waving 动画；点击开复习面板；本轮完成 = jumping 开心动画；全屏/共享时隐身。
- 待机呼吸浮动（idle 动画）。

### 宠物包导入（与 Codex / petdex.dev 同流程）

目录约定：

```
~/Library/Application Support/WordPal/Pets/
└── <pet-id>/
    ├── pet.json          # 兼容字段：id / displayName / description / spritesheetPath
    └── spritesheet.webp  # 或 .png
```

- **布局自动识别**：v1 = 1536×1872（8 列 × 9 行），v2 = 1536×2288（8 列 × 11 行）；单元格恒为 192×208。
- **状态映射**（缺行回退 idle，任何包都可用）：

| 应用状态 | 精灵图行 |
|---|---|
| 待机 | 0 idle |
| 有词到期 | 3 waving |
| 本轮完成 | 4 jumping |
| 连续"不认识"共情 | 5 failed |
| 复习进行中 | 8 review |

- **导入方式**：设置页拖拽文件夹 / zip，或"打开宠物目录"手动放入。
- **校验**：尺寸必须精确匹配 v1/v2、含 alpha 通道、必需格非全透明；不合格给明确报错。
- **设置页管理**：宠物列表 + 动画预览 + 点击启用。
- v2 的 16 朝向行 MVP 不用；二期可做"眼神跟随鼠标"。
- 版权：导入机制中立，用户个人使用下载形象无问题；产品若内置分发形象需各自确认授权。

### 交互参考

可交互 mockup：`docs/mockups/wordpal-review-flow.html`（浏览器打开，含 Kun Like 宠物包实际形象、两种提醒模式对比、完整复习流程）。

## 5. 数据模型与架构

### 数据（本地 SQLite，GRDB.swift）

- `Word`：id、term、phonetic、pos、contextMeaning（语境义）、generalMeaning、sentence（原句）、source（可选）、status（learning / graduated / archived）、leechCount、createdAt。
- `CardState`：wordId、stability、difficulty、elapsedDays、scheduledDays、reps、lapses、state（new / learning / review / relearning）、dueAt、lastReviewAt。
- `ReviewLog`：id、wordId、rating（1/2/3）、reviewedAt、elapsedDays。
- 设置：UserDefaults；API key：Keychain；宠物包：目录扫描，不入库。

### 架构

```
WordKit（Swift Package，共享核心，未来 iOS 复用）
├── Models        数据模型
├── Scheduler     FSRS 封装（swift-fsrs）
├── Store         SQLite 持久化 + 到期查询
├── LLMClient     OpenAI 兼容接口 + prompt 模板 + 断网兜底
└── PetPack       宠物包扫描 / 校验 / v1·v2 布局识别

MacApp（SwiftUI + AppKit 桥接）
├── MenuBarExtra    菜单栏：到期数、词库、设置、暂停提醒
├── HotKey          全局快捷键（Carbon RegisterEventHotKey，无需辅助功能权限）
├── CapturePanel    存词输入面板
├── ReviewPanel     复习闪卡面板（non-activating NSPanel）
├── CompanionPanel  伙伴浮动面板（canJoinAllSpaces、可拖拽）
├── SpriteAnimator  精灵图逐帧播放
├── SystemState     全屏 / 专注 / 屏幕共享检测
└── SettingsView    API、快捷键、模式、上限、宠物管理
```

### 技术栈与依赖

- Swift 6 / SwiftUI + AppKit，Xcode 构建，SPM 依赖：
  - swift-fsrs（FSRS 算法）
  - GRDB.swift（SQLite）
  - HotKey（soffes/HotKey，全局快捷键封装）
- 数据全部本地；iCloud 同步二期再议。

## 6. MVP 范围

### 做

1. 快捷键存词闭环（词/整句 → LLM → 勾选入库；断网兜底、重复词检测）
2. FSRS 三键闪卡复习（空格翻面、1/2/3 评分、Esc 顺延）
3. 桌面伙伴 + 宠物包导入（v1/v2、状态映射、拖拽、角标）
4. 不打扰检测 + 三档提醒模式
5. 菜单栏 + 词库列表（查看 / 归档 / 重置进度）+ 设置页
6. 保护机制：每日新词上限、每次 5 词、leech 标记

### 不做（二期）

iCloud 同步、iOS 端（通知 + 小组件 + Share Extension）、统计图表、TTS 发音、导出 Anki、词根词缀、伙伴眼神跟随。

## 7. 实现里程碑与验收

| 里程碑 | 内容 | 验收标准 |
|---|---|---|
| M1 | WordKit 核心 + 单元测试 | FSRS 调度正确性、LLM 解析、宠物包校验测试通过 |
| M2 | 存词闭环 | 任意 app 按 ⌃⌥W，存入例句中两个生词，释义与原句正确 |
| M3 | 复习闭环 | 到期自动弹窗；三键自评后下次时间按 FSRS 正确拉长 |
| M4 | 伙伴 + 宠物包 + 不打扰 | 导入 kun-like 包直接可用；全屏时不弹窗只留角标 |
| M5 | 菜单栏 + 词库 + 设置 + 打磨 | 全流程真机体验通过；每日上限 / 顺延 / leech 生效 |

## 8. 关键决策记录

- 认词目标 → 闪卡自评式，不做拼写/选择题（用户确认）
- FSRS 而非 SM-2 / 固定艾宾浩斯（复习量更优，有成熟 Swift 实现）
- Swift + SwiftUI 原生而非 Tauri/Electron（系统能力一等公民；Apple 双端共享 WordKit；用户为后端开发，未来 iOS 复用核心）
- 桌面伙伴进 MVP（用户明确要求），宠物包兼容 Codex/petdex 格式（用户提供的 kun-like 包已验证）
- LLM 查词（OpenAI 兼容），不用本地词典（用户确认，要语境义）
- 调研结论：GitHub 无完整命中需求的现成项目（词忆 Word-Memo、ebbinghaus-review-clock、Avorio、Read Frog、ToastFish 等各有缺项），故自研
