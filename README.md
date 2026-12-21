# 隨口記（SayLedger）

說一句話就記好一筆帳。iOS 26+／SwiftUI／SwiftData，資料只存在本機（之後可開 iCloud 同步）。

## 快速開始

1. 用 Xcode 26 打開 `SayLedger.xcodeproj`
2. 第一次開啟會解析套件（SwiftLintPlugins），等它跑完
3. 選 target **SayLedger → Signing & Capabilities → Team** 選你的帳號
4. 第一次 Build 時 Xcode 會問 SwiftLint plugin 要不要信任，按 **Trust & Enable**（App target 與 SayLedgerCore 各一次）
5. 裝到 iPhone 執行；第一次按「記一筆」會詢問麥克風與語音辨識權限（只問一次）

> 語音辨識在模擬器上不穩定，請用實機測試語音。

## 跑解析引擎測試

解析引擎是獨立的 Swift Package，不用開模擬器：

```bash
cd Packages/SayLedgerCore
swift test
```

或在 Xcode 開 `Packages/SayLedgerCore/Package.swift`，按 ⌘U。

測試涵蓋 12 個驗收案例＋不誤拆、中文數字、帳務月份等，**每次改解析邏輯都要全過**。

## 架構

```
SP/
├── SayLedger.xcodeproj         # Xcode 16+ 同步資料夾：SayLedger/ 底下新增檔案會自動加入
├── SayLedger/                  # App target（UI 層，預設 MainActor 隔離）
│   ├── App/                    # 進入點、底部分頁
│   ├── Data/                   # SwiftData 模型、LedgerStore（Repository）、備份、預設資料
│   ├── Services/               # VoiceInputService（SFSpeechRecognizer）
│   ├── Features/               # Capture（記一筆）/ Form / Home / Records / Stats / Settings
│   └── Shared/                 # 主題色、共用元件、Toast
├── Packages/SayLedgerCore/     # 純 Swift 解析引擎＋單元測試（不依賴 UI 與 SwiftData）
├── docs/SPEC.md                # 規格（以此為準）
└── .swiftlint.yml
```

| 決策 | 理由 |
|---|---|
| 解析引擎獨立成 SPM 套件 | 可單獨跑測試；改解析不會影響 UI，也不怕回歸 |
| 規則引擎為主，不依賴 AI | 同步、毫秒級、可測試，記帳流程永遠不會卡住 |
| 日期存 `dayKey: Int`（yyyyMMdd） | 避開時區換算；SwiftData 用整數比較做區間查詢、可建索引 |
| 模型照 CloudKit 規則設計 | 屬性都有預設值、關聯都 optional、不用 `.unique`，之後開同步不用改 schema |
| `@Observable` + async/await，不用 Combine | Swift 6 嚴格併發下最順；`.task(id:)` 處理 debounce 與生命週期 |
| VoiceInputService 標成 `nonisolated` | 音訊 tap 與辨識 callback 在背景執行緒，避免 MainActor 執行期檢查 crash |

## 廣告與付費

橫幅＋全螢幕＋獎勵廣告（AdMob），NT$30 一次購買「移除廣告」（StoreKit 2 內購）。
規則、架構、本機測試方式與上架前檢查清單見 [docs/MONETIZATION.md](docs/MONETIZATION.md)。

## 分析與錯誤回報

Firebase Analytics＋Crashlytics＋Performance＋Remote Config（遠端調廣告頻率）。設定檔不進版控，
事件一覽、Xcode Cloud 設定與後台步驟見 [docs/FIREBASE.md](docs/FIREBASE.md)。

## 開啟 iCloud 同步（需要付費開發者帳號）

1. Target → Signing & Capabilities → `+ Capability` → **iCloud**，勾 CloudKit，新增 container
2. 再加 **Background Modes** → 勾 Remote notifications
3. `SayLedgerApp.swift` 把 `cloudKitDatabase: .none` 改成 `.automatic`

## 目前狀態與已知限制

- ⚠️ 這版是在沒有 Xcode 的環境寫的，**尚未實際編譯**。解析邏輯已用同演算法的原型跑過全部驗收案例，但 Swift 版第一次 build 可能有少量編譯錯誤，把錯誤訊息貼回來即可修正。
- 尚未做：Widget、Siri、iCloud 同步、定期收支、交易圖片、AI（Foundation Models）解析加強、多選批次操作、計算機鍵盤。
