# 单词本 WordPal

macOS 桌面生词本：⌃⌥W 存词（支持整句 LLM 语境提取），FSRS 间隔重复，桌面伙伴提醒复习。

## 构建运行

    bash scripts/make-app.sh
    open build/WordPal.app

图标源图在 `assets/`；换图后可先跑 `bash scripts/build-icns.sh` 再打包。装到本机：把 `build/WordPal.app` 拖进「应用程序」。

生成安装盘（拖到 Applications）：

    bash scripts/make-dmg.sh
    open build/WordPal-0.1.0.dmg

## 使用

1. 设置 → LLM：填 Base URL / 模型 / API Key（OpenAI 兼容）
2. 任意应用按 ⌃⌥W，输入单词或整句，回车，勾选存入
3. 到期时伙伴冒角标 / 自动弹窗：空格翻面，1/2/3 自评，Esc 顺延
4. 设置 → 宠物：拖入 petdex.dev 下载的宠物包即可换形象

## 开发

    swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
    swift build

设计文档：docs/superpowers/specs/2026-12-08-wordpal-design.md
实现计划：docs/superpowers/plans/2026-12-08-wordpal-mvp.md
