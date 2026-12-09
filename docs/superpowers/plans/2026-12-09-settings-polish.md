# 设置页打磨 Implementation Plan

> **For agentic workers:** 按任务顺序执行；规格见 `docs/superpowers/specs/2026-12-09-settings-polish-design.md`。环境：CLT 无 `@State`，用 ViewModel；测试命令带 testing plugin-path。

**Goal:** 合并通用+LLM 为一页；数字可输入；自定义快捷键录制；修复桌面伙伴可见性。

**Architecture:** `SettingsView` 改为双 Tab（设置/宠物）；`HotKeyManager` 支持预设与 carbon 自定义；`CompanionPanel` 坐标钳制。

**Tech Stack:** SwiftUI + AppKit、HotKey（`carbonKeyCode`/`carbonModifiers`）

---

### Task 1: Settings + HotKey 持久化与注册

**Files:**
- Modify: `Sources/WordPal/Settings.swift`
- Modify: `Sources/WordPal/HotKeyManager.swift`

- [ ] `ReminderMode.label` 缩短为三档短文案
- [ ] `hotkeyPreset == -1` 表示自定义；增加 `hotkeyCarbonKeyCode` / `hotkeyCarbonModifiers`
- [ ] `HotKeyManager.applyFromSettings()`：预设走 `presets`，自定义走 `HotKey(carbonKeyCode:carbonModifiers:)`；提供 `displayLabel`、`beginRecording` 所需辅助（符号串）
- [ ] `swift build`

### Task 2: 设置 UI 合并与 LLM/数字行

**Files:**
- Modify: `Sources/WordPal/SettingsView.swift`

- [ ] Tab：设置（通用+分割+LLM）/ 宠物；窗口约 560×520，可滚动
- [ ] 数字行：HStack 两框，TextField 绑定字符串或 Int，失焦夹紧
- [ ] LLM：短标签 + 下方灰字示例 + 限宽
- [ ] 快捷键：Picker 预设+自定义；录制态用 local monitor 捕键
- [ ] 仅菜单栏灰字说明
- [ ] `swift build` + 真机打开设置走查

### Task 3: 伙伴可见性

**Files:**
- Modify: `Sources/WordPal/CompanionPanel.swift`

- [ ] `clampPositionToVisibleScreens`：越界则重置默认
- [ ] `start`/`updateVisibility` 调用钳制；非隐藏时 `orderFrontRegardless`
- [ ] 构建验收：非 menuBarOnly 时桌面可见伙伴
- [ ] Commit
