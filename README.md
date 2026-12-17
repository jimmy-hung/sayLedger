# SayLedgerCore

SayLedger（語音／文字記帳）的核心邏輯 Swift Package。一句口語化的中文記帳描述，會被解析成「確認卡草稿」。另外也提供帳務月份計算等純邏輯。

- 純 Swift、無 UI、無持久化相依，可以單獨測試
- 規則引擎是同步的純函式，毫秒等級就能跑完，不依賴網路或 LLM

## 需求

- Swift 6.0（Swift 6 language mode）
- iOS 18+ / macOS 14+

## 安裝

在 `Package.swift` 加入（本地路徑引用）：

```swift
dependencies: [
    .package(path: "../Packages/SayLedgerCore")
],
targets: [
    .target(name: "YourApp", dependencies: ["SayLedgerCore"])
]
```

## 使用方式

### 解析一句話

```swift
import SayLedgerCore

let context = ParseContext(
    today: DayKey(Date()),
    accountNames: ["現金", "銀行帳戶", "悠遊卡"],
    expenseCategories: ["飲食", "交通", "購物", "日用品"],
    incomeCategories: ["薪資", "獎金"]
)

let draft = RuleParser.parse("在康是美買衛生紙69膠帶25用現金付款", context: context)
// draft.merchant     == "康是美"
// draft.items        == [衛生紙 69, 膠帶 25]（分類：日用品）
// draft.paymentName  == "現金"
```

`ParseDraft` 只是草稿，**不會直接寫入帳本**，一定要先經過確認卡讓使用者確認：

| 屬性 | 意義 |
| --- | --- |
| `needsPaymentMethod` | 沒講付款方式，確認卡要請使用者補上（不會自動套預設值） |
| `hasMissingAmount` | 有品項沒有金額，確認卡要用紅框提示 |
| `ParsedItem.isAllocated` | 金額是由總額分配出來的，介面要標示「分配金額，可修改」 |
| `isNewPayment` / `isNewTransferTo` | 帳本裡還沒有這個帳戶，存入時會自動新增 |
| `warnings` | `truncatedText`（超過 300 字）、`tooManyItems`（超過 10 項）、`nothingFound` |

### 解析流程

```
正規化 → 日期 → 中文金額 → 轉帳 → 付款方式 → 商家 → 總額 → 收入判斷 → 品項 → 分類
```

順序會影響結果。例如日期必須先抽出來，日期後面的逗號才不會被當成品項分隔符號。

### 帳務月份

支援自訂「每月起始日」（限制在 1～28 日）：

```swift
let month = PeriodCalculator.month(containing: today, startDay: 25)   // 例：2026-12 = 12/25～1/24
let range = PeriodCalculator.range(for: month, startDay: 25)
let left  = PeriodCalculator.remainingDays(in: range, today: today)

Allocation.split(total: 95, count: 2)  // [48, 47]
```

## 專案結構

```
Sources/SayLedgerCore/
├── Models/      DayKey（yyyyMMdd 整數日期）、TransactionKind
├── Parsing/     RuleParser 與各個 Extractor、分類器、內建詞庫
└── Finance/     PeriodCalculator、Allocation
Tests/SayLedgerCoreTests/
└── AcceptanceTests.swift   規格驗收案例
```

### 設計說明：為什麼用 `DayKey` 而不用 `Date`

記帳在意的是「哪一天」，不是「哪一個時間點」。用整數 `yyyyMMdd` 來存有兩個好處：

- 不需要換算時區，出國時日期也不會跑掉
- SwiftData `#Predicate` 可以直接用整數比較做區間查詢，速度快，也可以建索引

## 測試

```bash
swift test
```

`AcceptanceTests` 是規格驗收案例，涵蓋多品項、標點拆分、總額分配、相對日期、中文數字、轉帳、收入、學習偏好、帳務月份等情境。**只要修改解析邏輯，這些案例就必須全部通過。**

## Lint

建置時會透過 `SwiftLintBuildToolPlugin` 自動執行 SwiftLint。設定檔 `.swiftlint.yml` 繼承上層的 `../../.swiftlint.yml`。
