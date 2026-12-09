# DMG 安装盘实现计划

**Goal:** 产出可双击打开的 `WordPal-0.1.0.dmg`：窗口内含 App + Applications 快捷方式，拖过去即安装；卷宗尽量使用 App 图标。

**Approach:** 零新依赖优先 — `hdiutil` 组盘；若本机已装 `create-dmg` 则走更美观布局。`make-dmg.sh` 先确保 `make-app.sh` 成功。

## 文件

- Create: `scripts/make-dmg.sh`
- Modify: `README.md`（DMG 一行说明）

### Task 1

- [ ] 实现 `make-dmg.sh`：stage 目录复制 `.app`、链到 `/Applications`、可选 `.VolumeIcon.icns`、生成 `build/WordPal-<version>.dmg`
- [ ] 跑通并打开验证
- [ ] 更新 README、提交
