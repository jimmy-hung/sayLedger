# 風格與吉祥物系統

風格（Theme）和吉祥物（Mascot）都是**資料驅動**的：每一個都是一個 JSON 檔，App 啟動時自動載入，出現在「我的 → 風格與吉祥物」。新增時不需要改程式碼。

## 架構

```
SayLedger/
├── Appearance/
│   ├── ColorToken.swift        # 顏色運算（HEX、HSL、混色、WCAG 對比）
│   ├── ThemeSpec.swift         # 風格 JSON 格式、配色產生器、ThemeStyle
│   ├── MascotSpec.swift        # 吉祥物 JSON 格式、9 種情緒
│   ├── CritterRig.swift        # 參數化小動物繪製模板（MascotRig 協定）
│   ├── MascotView.swift        # 吉祥物元件、首頁互動卡片
│   └── AppearanceStore.swift   # 載入 JSON、目前選用的風格與角色
└── Resources/
    ├── theme.mikan.json        # A 蜜柑日常
    ├── theme.soda.json         # B 汽水玻璃
    ├── mascot.ating.json       # 阿聽（耳廓狐）
    ├── mascot.dingding.json    # 叮叮（小豬撲滿）
    └── mascot.tuntun.json      # 囤囤（倉鼠）
```

- 畫面一律透過 `Theme.xxx`（例如 `Theme.primary`、`Theme.card`）取色，不寫死顏色。切換風格後，所有讀到這些值的畫面會自動重畫。
- 吉祥物一律用 `MascotView(mood:size:)`，畫出「目前選用」的角色。
- 檔名規則：`theme.` 開頭是風格，`mascot.` 開頭是吉祥物，副檔名 `.json`。

## 新增一個風格

**最快的方法：只給主色，其餘自動推算**

```json
{
  "schema": 1,
  "id": "matcha",
  "name": "抹茶",
  "defaultMascot": "tuntun",
  "surface": "solid",
  "seed": { "primary": "#5A9E6F" }
}
```

存成 `SayLedger/Resources/theme.matcha.json`，build 後就會出現。產生器會從主色推算整套淺色和深色配色，文字顏色自動調到對比 4.5 以上（WCAG AA）。

**要微調：在 `light` / `dark` 裡覆蓋個別欄位**

寫了的欄位會蓋掉推算值，沒寫的照推算。完整欄位見 `docs/templates/theme.template.json`。

**從現有風格複製**

在 App 的「風格與吉祥物 → 匯出目前風格為範本」，會得到一份所有欄位都展開好的 JSON。改數值後放回 Resources 即可。

| 欄位 | 說明 |
|---|---|
| `surface` | `solid` 實色卡片／`glass` 毛玻璃（開啟「降低透明度」時自動改實色） |
| `decoration` | `none`／`blobs`（背景漂浮色塊，顏色在 `seed.blobs`） |
| `cornerRadius` | 卡片圓角 |
| `font` | `rounded`／`standard`／`serif` |
| `defaultMascot` | 這個風格預設搭配的吉祥物 id |

## 新增一隻吉祥物

吉祥物用 `critter` 模板繪製：由 **部件**（耳朵、鼻子、尾巴、腳、特殊配件）＋**顏色**＋**臉部位置** 組成。9 種情緒的表情和動作所有角色共用，新角色不用重畫情緒。

1. 匯出現有角色為範本（或複製 `docs/templates/mascot.template.json`）
2. 改 `id`、`name`、`colors`，從下表挑部件
3. 存成 `SayLedger/Resources/mascot.<id>.json`

| 部件 | 可選值 |
|---|---|
| `build` | `headAndBody`（大頭＋小身體）、`round`（一整顆圓） |
| `ears` | `tallPointed`、`triangle`、`round` |
| `nose` | `dot`、`snout`、`small` |
| `tail` | `curl`、`nub`、`stub`、`none` |
| `legs` | `feet`、`stubby`、`paws` |
| `extra` | `none`、`coinSlot`、`cheekPouches` |

臉部位置（120×120 座標）：`eyeY`、`eyeDX`、`mouthY`、`blushY`、`blushDX`。

**需要新的部件形狀**：在 `CritterParts` 的 enum 加一個 case，再到 `CritterRig` 對應的 `draw…` 函式加上畫法。舊角色不受影響。

**需要完全不同的畫法**（例如設計師交付 Rive 動畫或逐格圖片）：實作 `MascotRig` 協定，在 `MascotRigRegistry` 依 JSON 的 `rig` 名稱分派。

## 吉祥物出現的地方

| 位置 | 情緒 |
|---|---|
| 首頁卡片 | 依帳本狀態：超支大哭、快超支擔心、4 天以上沒記帳睡覺，其餘待機。點擊換話＋震動、連點 5 下轉圈、長按直接開始語音記帳 |
| 記一筆：聆聽中 | 聆聽中 |
| 選擇組合 | 整理中 |
| 確認卡有缺資料 | 疑惑 |
| 存入成功的提示 | 開心 |
| 空狀態 | 招手；搜尋沒結果是疑惑 |
