# Firebase（Analytics／Crashlytics／Performance／Remote Config）

## 架構

```
畫面／資料層 ──► Telemetry（唯一 import Firebase 的地方，在 SayLedger/Telemetry/）
                   ├─ Analytics：TelemetryEvent 定義的事件、按鈕點擊、畫面瀏覽、StoreKit 2 購買
                   ├─ Crashlytics：當機 + 非致命錯誤（存檔、購買、還原、語音辨識…）
                   ├─ Performance：啟動時間、畫面卡頓、網路請求（自動）＋關鍵流程耗時（自訂 trace）
                   └─ RemoteSettings：Remote Config，目前用來遠端調整廣告頻率
```

- 找不到 `GoogleService-Info.plist` 時 Firebase 完全不啟動，App 照常運作（所有呼叫變成 no-op）。
- Debug 版不上傳當機紀錄與效能資料；Analytics 用 DebugView 檢視（見下方）。
- 使用者可在「我的 › 隱私 › 分析與錯誤回報」關閉。

## 隱私原則

| 會送 | 不會送 |
|---|---|
| 商家、金額、分類、付款方式、品項數 | 原句（使用者講的整句話）、品名 |
| 按鈕點擊、畫面、解析與修正統計 | 使用者 ID（維持匿名） |

- Info.plist 設定 `GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_PERSONALIZATION_SIGNALS = NO`：分析資料不用於廣告個人化。
- 歐盟等受規範地區依 UMP 同意結果設定 Consent Mode，廣告相關同意一律拒絕。

## 設定檔（不進版控）

`SayLedger/Resources/GoogleService-Info.plist` 已列在 `.gitignore`。

- **本機**：把 Firebase Console 下載的檔案放到上面的路徑。
- **Xcode Cloud**：`ci_scripts/ci_post_clone.sh` 會從環境變數寫出檔案。
  1. 本機執行 `base64 -i SayLedger/Resources/GoogleService-Info.plist | pbcopy`
  2. App Store Connect › Xcode Cloud › Workflow › Environment › 新增變數
     `GOOGLE_SERVICE_INFO_PLIST_BASE64`，貼上內容，**勾選 Secret**
  3. 沒設定時 build 仍會成功，但那個版本沒有 Firebase（log 會出現 warning）

## dSYM 上傳

Target 的 Build Phases 最後一步「Upload dSYM to Crashlytics」。只在 Release 執行；找不到設定檔時略過、不讓 build 失敗。
為了讓腳本能自行判斷檔案是否存在，這個 target 的 `ENABLE_USER_SCRIPT_SANDBOXING = NO`。

第一次從 Xcode Cloud 出版後，到 Firebase Console › Crashlytics 確認沒有「缺少 dSYM」的提示。

## Remote Config 參數（廣告頻率）

後台沒設定時使用 App 內建預設值，行為和原本一樣。超出範圍的值會被忽略。

| 鍵 | 預設 | 範圍 | 說明 |
|---|---|---|---|
| `interstitial_daily_threshold` | 5 | 1–100 | 當天第幾筆起才可能出現插頁廣告 |
| `interstitial_daily_cap` | 2 | 0–20 | 插頁每天最多幾次（0＝關閉插頁） |
| `interstitial_min_interval_seconds` | 180 | 30–86400 | 插頁間隔秒數 |
| `reward_invites_per_week` | 2 | 0–14 | 每 7 天最多主動邀請幾次（0＝不主動邀請） |
| `reward_invite_min_gap_hours` | 48 | 1–336 | 兩次邀請間隔小時 |
| `reward_ad_free_days` | 2 | 1–30 | 看一支獎勵廣告免廣告幾天 |
| `reward_ad_free_max_days` | 7 | 1–90 | 免廣告累計上限天數 |

新值在 App 下次啟動時抓取，抓到後下一次判斷就生效。

## 事件一覽

| 事件 | 參數 |
|---|---|
| `capture_started` | `source`（voice／text） |
| `voice_fallback` | `reason`（no_permission／recognition_error／empty_transcript） |
| `capture_parsed` | `segments`、`items`、`has_payment`、`has_shared_total`、`warnings` |
| `typo_prompt` | `accepted` |
| `combo_shown`／`combo_applied`／`combo_skipped` | `picked_items` |
| `transaction_saved` | `kind`、`merchant`、`amount`、`value`、`items`、`payment`、`category`、`default_payment`、`source`（每個地點一筆） |
| `capture_saved` | `segments`、`items`、`total_amount`、`source` |
| `draft_corrected` | `category_changes`、`payment_changed`、`merchant_changed` |
| `capture_cancelled` | `phase`（停在哪一步） |
| `interstitial_shown`、`reward_invite_shown` | — |
| `reward_invite_response` | `action`（watch／later／paywall） |
| `reward_result` | `earned`、`source` |
| `ad_load_failed` | `format`、`code` |
| `remove_ads_viewed` | `source` |
| `purchase_result` | `result`（success／pending／cancelled／unverified／failed） |
| `restore_purchase` | `result` |
| `button_tap` | `button`、`screen` |
| `export_data`／`restore_backup` | `format`／`success`、`count` |
| `screen_view`（Firebase 內建） | `screen_name`（切換分頁時） |

購買另外用 `Analytics.logTransaction` 記錄 StoreKit 2 交易（Firebase 會產生 `in_app_purchase`）。

### 後台要做：註冊自訂維度

GA4 報表只顯示**已註冊**的自訂參數。到 Firebase Console › Analytics › Custom definitions 新增：

- 事件範圍維度：`button`、`screen`、`merchant`、`payment`、`category`、`kind`、`source`、`reason`、`action`、`result`、`format`、`phase`
- 自訂指標：`amount`、`items`、`segments`、`total_amount`、`category_changes`

`value` 是 GA4 保留參數，不用註冊即可加總金額。

## 效能（Performance）

全部免費（Spark 方案即可）。SDK 自動收集：App 啟動時間、前景／背景時間、畫面算繪（慢幀、凍結幀）、網路請求（含 AdMob）。

自訂 trace（`Telemetry.measure` / `Telemetry.startTrace`）：

| Trace | 量什麼 | 屬性／指標 |
|---|---|---|
| `voice_session` | 開始聆聽到結束（含停頓等待） | `result`（transcribed／失敗原因） |
| `capture_parse` | 規則解析＋建立確認卡 | `segments`、`items`、`source` |
| `capture_save` | 確認卡存入資料庫 | `items` |
| `export_csv`／`export_json` | 匯出 | — |
| `restore_backup` | 從備份還原 | `records` |

`capture_parse` 正常應在毫秒級；變慢通常代表詞彙表或帳本資料量成長，要優化比對邏輯。
資料約 12～24 小時後出現在 Firebase Console › Performance。

## 本機檢視事件（DebugView）

Xcode › Edit Scheme › Run › Arguments Passed On Launch 加 `-FIRDebugEnabled`，
執行後到 Firebase Console › Analytics › DebugView 會即時看到事件。
