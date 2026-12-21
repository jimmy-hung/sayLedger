# 廣告與付費（移除廣告內購）

## 規則一覽（全部在 `SayLedger/Monetization/MonetizationConfig.swift`）

| 項目 | 規則 |
|---|---|
| 橫幅廣告 | 只在「明細」「統計」頁底部；記帳流程中永遠不出現 |
| 全螢幕（插頁式） | 當天新增第 5 筆起才可能出現；每天最多 2 次、間隔至少 3 分鐘；只在記帳面板關閉後顯示 |
| 獎勵廣告邀請 | 每 7 天最多主動跳 2 次、兩次至少隔 2 天；只是「邀請」，使用者按了才播放 |
| 獎勵內容 | 每看一支免廣告 2 天，可累計，從現在起最多 7 天 |
| 主動觀看 | 「我的 › 免廣告」可隨時自己點（不受每週邀請次數限制，只受 7 天上限） |
| 移除廣告 | NT$30 一次購買（非消耗型）`tw.sayledger.app.removeads`，永久移除所有廣告；購買後不初始化廣告 SDK |

同一個時機只會出現一種：先判斷全螢幕廣告，沒有才考慮邀請。免廣告期間兩種都不出現。

## 架構

```
LedgerStore ──onTransactionsCreated──► AdsCoordinator ◄── EntitlementStore（StoreKit 2）
                                         │      │
                                    AdPolicy   AdNetwork（protocol）
                                  （規則／計數）   ├─ GoogleAdNetwork（唯一 import 廣告 SDK 的檔案）
                                                 └─ NoAdNetwork（測試／Preview）
```

- **資料層不認識廣告**：`LedgerStore` 只通知「新增了幾筆」，頻率由 `AdPolicy` 決定。
- **權限以 StoreKit 為準**：不存在 UserDefaults；交易在裝置上驗證簽章，換手機用「恢復購買」。
- **免廣告期限存在本機**：偵測到手機時間往回調時，會保留「剩餘時長」重新起算，調時間拿不到額外天數。
- **記帳內容絕不傳給廣告 SDK**。

## 本機測試

1. **購買**：Product › Scheme › Edit Scheme… › Run › Options › StoreKit Configuration 選 `SayLedger.storekit`（在專案的 Config 群組）。之後在模擬器就能測購買、退款（Debug › StoreKit › Manage Transactions）。
2. **廣告**：Debug 一律是 Google 測試 ID，會顯示「Test Ad」。不要用正式 ID 自己點，帳號可能被停權。
3. **快速觸發全螢幕廣告**：暫時把 `interstitialDailyThreshold` 改成 1。

## 上架前檢查清單

- [x] AdMob 後台建立應用程式與 3 個廣告單元（橫幅、插頁式、獎勵）
- [x] `MonetizationConfig.swift` 的 Release 區塊換成正式廣告單元 ID
- [x] Build Settings › `GAD_APPLICATION_ID` 換成正式應用程式 ID（Debug／Release 都用正式的）
- [ ] AdMob › 隱私權與訊息：建立 GDPR 同意訊息（UMP 會自動顯示）與 IDFA 說明訊息
- [ ] App Store Connect：簽「付費 App 協議」（稅務、銀行），建立非消耗型 IAP `tw.sayledger.app.removeads`（價格 NT$30）並送審
- [ ] App 隱私標籤：加上「識別碼（裝置 ID）」「使用資料（廣告資料）」「購買項目」，並勾選用於第三方廣告
- [ ] app-ads.txt：放在 App Store 上填的開發者網站根目錄
- [ ] 上架後：AdMob App 連結 App Store 上架頁，再到 AdMob › 已連結的服務 把「隨口記」連到 Firebase 專案 sayLedger 的既有 iOS App（未上架前只能選建立新的 App，不要選）
