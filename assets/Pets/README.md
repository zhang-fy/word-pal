# 预设伙伴包

本目录存放打进安装包的预设宠物。素材来自 [Petdex](https://petdex.dev)，**版权归各宠物投稿作者**（按其在 Petdex 申报的许可），**不属于** WordPal，也**不属于** petdex.dev 网站本身。详见仓库根目录 `THIRD_PARTY_NOTICES.md`。

自行添加时：把宠物包解压后放进本目录，再运行 `bash scripts/make-app.sh`。

## 目录结构

```
assets/Pets/
├── README.md
└── <pet-id>/
    ├── pet.json
    └── spritesheet.webp   # 或 .png，以 pet.json 里 spritesheetPath 为准
```

`pet.json` 最少字段：

```json
{
  "id": "kun-like",
  "displayName": "Kun Like",
  "description": "",
  "spritesheetPath": "spritesheet.webp"
}
```

精灵图须为 petdex v1（1536×1872）或 v2（1536×2288）。

## 行为说明

- 仅**含有 `pet.json`** 的子文件夹会打进 App。
- 用户首次启动时拷到 `~/Library/Application Support/WordPal/Pets/`；本机已有同名文件夹则**不覆盖**。
- 设置页仍可继续导入其它宠物包。
