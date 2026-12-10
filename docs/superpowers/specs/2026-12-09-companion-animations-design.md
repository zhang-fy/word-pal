# 伙伴动作利用设计

**日期：** 2026-12-09  
**状态：** 已确认，进入实现

## 目标

接上闲置精灵行：`failed`、`review`，并加原地 ambient 短时互动。

## 优先级

`jumping` > `failed` > 拖动跑 > `review` > ambient > 到期 `waving` / `idle`

## 触发

| 动作 | 触发 | 时长 |
|---|---|---|
| jumping | 本轮复习完成 | ~2s（已有） |
| failed | 每次「不认识」 | ~1.5s |
| review | 复习面板可见 | 持续 |
| ambient | 待机无到期；25–45s 随机间隔 | ~2s，不位移 |
| ambient 池 | running / waiting / 偶发 waving | 缺行回退 idle |

## 非目标

窗口自行走位、动作预览页、连续 N 次才 failed。
