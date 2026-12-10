# 存词/复习系统朗读设计

**日期：** 2026-12-09  
**状态：** 已确认，进入实现

## 目标

在存词候选与复习弹窗提供手动「朗读单词」；设置可选本机英文系统音色与语速。

## 决策

| 项 | 选择 |
|---|---|
| 触发 | 仅手动喇叭按钮 |
| 引擎 | `AVSpeechSynthesizer`（系统） |
| 内容 | 只读 `term` |
| 音色 | 设置列出本机英文音色 + 语速 + 试听 |
| 不做 | 自动读、例句读、快捷键、单词本喇叭、在线 TTS、内置音色包 |

## 架构

```
AppSettings (voiceIdentifier / speechRate)
        │
SpeechService ──► AVSpeechSynthesizer
  speak / stop / availableEnglishVoices
        ▲
存词候选 · 复习词条 · 设置试听
```

## 界面

- **存词：** 候选行词条旁喇叭；点读该行 term，不改勾选。
- **复习：** 大标题旁喇叭（正反面均可）；读当前 term。
- **设置 → 通用：** 英文音色 Picker、语速滑条、试听；提示可在系统设置下载高品质音色。
- 连点先 stop 再播；关面板 stop；空 term 不播。

## 设置字段

| Key | 默认 |
|---|---|
| `speechVoiceIdentifier` | 空 → 自动选最佳 `en`（优先 en-US） |
| `speechRate` | `AVSpeechUtteranceDefaultSpeechRate` |

已存 identifier 失效时回退自动选择。

## 非目标（另议）

内置预设伙伴、闲置动画映射——不在本规格范围。
