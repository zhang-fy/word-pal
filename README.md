# 单词本 WordPal

macOS 桌面生词本：快捷键存词（支持整句 LLM 语境提取），FSRS 间隔重复，桌面伙伴提醒复习；可选喝水 / 站立气泡提醒。

**要求：** macOS 14+

## 功能概览

- ⌃⌥W（可改）唤起存词；整句交给 OpenAI 兼容 LLM 抽词
- FSRS 复习：空格翻面，1 / 2 / 3 自评；再按空格可直接「认识」
- 桌面伙伴：到期招手、复习动作、健康提醒气泡
- 设置：模型、音色（默认优先 Karen en-AU）、健康提醒、保持率等

## 构建运行

```bash
bash scripts/make-app.sh
open build/WordPal.app
```

图标源图在 `assets/`；换图后可先跑 `bash scripts/build-icns.sh` 再打包。装到本机：把 `build/WordPal.app` 拖进「应用程序」。

生成安装盘：

```bash
bash scripts/make-dmg.sh
open build/WordPal-0.1.5.dmg
```

## 使用

1. 设置 → LLM：填 Base URL / 模型 / API Key（OpenAI 兼容）
2. 任意应用按快捷键，输入单词或整句，回车，勾选存入
3. 到期时伙伴冒角标 / 自动弹窗复习
4. 设置 → 宠物：可选用内置预设，或导入 [petdex.dev](https://petdex.dev) 宠物包

## 预设伙伴与版权

仓库 `assets/Pets/` 内若干形象下载自 [Petdex](https://petdex.dev)。

- **WordPal 源代码** 以本仓库 `LICENSE`（MIT）授权。
- **宠物像素画版权归各投稿作者**，遵循其在 Petdex 上申报的许可；Petdex 平台代码另见其仓库 MIT 说明。
- **不是**「版权归 petdex.dev 网站」或「版权归 WordPal」。完整说明见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) 与 [`assets/Pets/README.md`](assets/Pets/README.md)。

## 开发

```bash
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
swift build
```

设计文档：`docs/superpowers/specs/`

## 许可证

源代码：MIT。第三方宠物素材：见 `THIRD_PARTY_NOTICES.md`。
