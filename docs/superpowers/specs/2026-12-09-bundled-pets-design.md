# 预设伙伴内置设计

**日期：** 2026-12-09  
**状态：** 方案 1 已确认，进入实现

## 目标

自用/熟人分发：把 petdex 宠物包打进 App，开箱可选伙伴；本机已有同名包不覆盖。

## 流程

1. 开发者把包放入 `assets/Pets/<文件夹名>/`（含 `pet.json` + 精灵图）
2. `make-app.sh` 拷到 `WordPal.app/Contents/Resources/Pets/`
3. 启动时：Bundle 内每个子目录，若 `Application Support/WordPal/Pets/<同名>` 不存在则拷贝
4. 若未选过或所选 id 已失效 → 按 id 排序选用第一个
5. 保留设置页导入 / 打开目录

## 非目标

公开商用授权审查、覆盖更新本机包、「恢复预设」按钮、运行时只读 Bundle。
