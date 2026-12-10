# 相关形态（仅展示）

## 目标

复习翻面后，在主释义下展示最多 2 条同词根变体（如 approval → approved），帮助扩展记忆。不变成独立复习卡。

## 约定

- 存词时 LLM `extract` / `define` 一并返回 `relatedForms: [{term, meaning}]`
- 入库 `word.relatedForms`（JSON）；缺省 `[]`；解析失败不阻断存词
- 截断 2 条；丢弃空 term、与主词相同（大小写不敏感）
- 翻面后展示「相关形态」；正面不露；存词列表本轮不预览
- 旧词无数据则隐藏区块；本轮不做历史补全

## 非目标

变体一键入库、独立 FSRS、每次复习现拉 LLM
