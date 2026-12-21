# 多國語系

## 支援範圍

| 項目 | 支援 |
|---|---|
| 介面 | 繁體中文（原文）、English、Bahasa Melayu、日本語、한국어、ไทย、Filipino、Bahasa Indonesia |
| 記帳解析（語音＋打字） | 中文、英文 |
| 語音辨識 | `zh-TW`、`en-US`（「我的 › 語音 › 記帳語言」選擇） |

打字記帳會自動判斷語言：句子有中文字用中文解析，有英文字母用英文解析，只有數字時照「記帳語言」設定。

## 架構

```
SayLedger/Shared/L10n.swift          AppLanguage（8 種）、ParsingLanguage（中／英）、L10n.bundle
SayLedger/Resources/Localizable.xcstrings   介面字串（原文＝key）
SayLedger/Resources/InfoPlist.xcstrings     App 名稱、權限說明
SayLedgerCore/Parsing/DefaultNames.swift    預設分類／帳戶的 8 語名稱（建立資料＋解析對應）
SayLedgerCore/Parsing/English*.swift        英文解析器
```

### App 內即時切換

iOS 原生只支援「系統設定 › App › 語言」（切換後 App 重開）。這裡做 App 內切換：

| 字串來源 | 查翻譯的方式 |
|---|---|
| SwiftUI 字面字串 `Text("…")`、`Button("…")`、`.navigationTitle("…")` | 依環境的 `\.locale`（`RootView` 設定） |
| 程式組出的字串（toast、錯誤訊息、列舉名稱） | `String(localized: "…", bundle: .l10n)`，直接查選定語言的 `.lproj` |
| 主題／角色 JSON 的文字 | `L10n.dynamic(text)`，執行期查表，沒翻譯就原樣顯示 |

切換語言時 `RootView` 用 `.id(languageRaw)` 重建畫面，所有文字一次換掉。

**為什麼不用 `String(localized:)` 不帶 bundle**：那會依「系統語言」查表，App 內選的語言不會生效。

### 系統層的限制

- 權限對話框（麥克風、語音辨識、追蹤）由 iOS 顯示，跟隨**系統語言**，不受 App 內設定影響。
- App 名稱（主畫面圖示下方）也跟隨系統語言。

## 預設資料

新使用者第一次開 App 時，用當下的 App 語言建立分類與帳戶（`DataSeeder`）：
- 中文：現金、銀行帳戶、悠遊卡
- 其他語言：Cash／Tunai／現金…、Bank account…、Credit card…

之後切換語言**不會改名**，避免覆蓋使用者自己改過的名稱。

解析器的關鍵字表以中文預設名稱當「代號」，比對時透過 `DefaultNames.existing` 換成帳本裡的實際名稱。
所以英文帳本（Food、Cash）用中文記帳、中文帳本用英文記帳，分類和付款方式都對得上。

## 新增或修改字串

1. 介面字面字串直接寫中文：`Text("新功能")`。
2. 程式裡的字串用 `String(localized: "新功能", bundle: .l10n)`，**一定要帶 `bundle: .l10n`**。
3. 在 Xcode 開 `Localizable.xcstrings`，build 後新字串會自動出現，補上 7 種語言翻譯。
4. 有數量的英文句子用 Plural 變化（one／other）。

## 新增語言

1. `AppLanguage` 加一個 case（`rawValue` 用 `.lproj` 代碼）與 `nativeName`。
2. `DefaultNames.languages` 與 `table` 每列補上該語言名稱。
3. 專案 `knownRegions` 加上語言代碼。
4. `Localizable.xcstrings`、`InfoPlist.xcstrings` 補翻譯。

## 公告

`SayLedger/Features/Settings/AnnouncementsView.swift` 的 `Announcements.all`：在最前面加一筆，`id` 不可重複。
使用者打開公告頁才算已讀；有未讀時「我的」分頁顯示徽章、設定列顯示「新」。

## 翻譯品質

第一版翻譯由 AI 產生，已檢查佔位符（`%@`、`%lld`）一致。正式上架前建議請母語使用者校對，
尤其是泰文、菲律賓文、馬來文的用字是否自然。
