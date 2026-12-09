# App 图标接入实现计划

> **For agentic workers:** 按任务顺序执行；本计划已获用户「开始」授权，可连续完成。

**Goal:** 将已确认的 1024 源图制成 `AppIcon.icns`，打进 `WordPal.app`，Finder/启动台可见图标。

**规格:** `docs/superpowers/specs/2026-12-09-app-icon-design.md`  
**源图:** `assets/wordpal-app-icon-1024.jpg`

## 文件

- Create: `assets/AppIcon.icns`（由 iconset 生成，提交仓库）
- Create: `scripts/build-icns.sh`（可从源图重生成 icns）
- Modify: `scripts/Info.plist`（`CFBundleIconFile`）
- Modify: `scripts/make-app.sh`（复制 icns 到 Resources）
- Modify: `README.md`（一句说明）

### Task 1: 生成 AppIcon.icns

- [x] 将 jpg 转 png；用 `sips` 生成 iconset 各尺寸；`iconutil -c icns` 输出 `assets/AppIcon.icns`
- [x] 保留 `scripts/build-icns.sh` 以便换图后重建

### Task 2: 打包接入

- [x] `Info.plist` 增加 `CFBundleIconFile` = `AppIcon`
- [x] `make-app.sh` 在 Resources 复制 `assets/AppIcon.icns`
- [x] `bash scripts/make-app.sh`；确认 `build/WordPal.app/Contents/Resources/AppIcon.icns` 存在
- [ ] 提交；README 补一行图标/打包说明
