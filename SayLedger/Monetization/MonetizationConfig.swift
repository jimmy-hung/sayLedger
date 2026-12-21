import Foundation

/// 廣告與付費的所有參數。要調整頻率或換 ID，只改這個檔。
nonisolated enum MonetizationConfig {
    // MARK: - StoreKit

    /// 「移除廣告」：一次購買（非消耗型）。App Store Connect 建立的產品 ID 要完全一樣。
    static let removeAdsProductID = "tw.sayledger.app.removeads"

    // 以下頻率參數可由 Firebase Remote Config 遠端調整（鍵名見 `RemoteSettings.Key`）。
    // 預設值（後台沒設定、沒網路時）：門檻 5 筆、每天 2 次、間隔 3 分鐘、每週邀請 2 次、
    // 邀請間隔 48 小時、每支 2 天、上限 7 天。

    // MARK: - 全螢幕（插頁式）廣告

    /// 當天「新增」第幾筆之後，才可能顯示。
    static var interstitialDailyThreshold: Int { RemoteSettings.shared.int(.interstitialDailyThreshold) }
    /// 每天最多顯示幾次。
    static var interstitialDailyCap: Int { RemoteSettings.shared.int(.interstitialDailyCap) }
    /// 兩次之間至少間隔。
    static var interstitialMinInterval: TimeInterval { RemoteSettings.shared.value(.interstitialMinIntervalSeconds) }

    // MARK: - 獎勵廣告（免廣告天數）

    /// 每 7 天內最多主動跳出幾次邀請（使用者在設定頁自己點不受此限）。
    static var rewardInvitesPerWeek: Int { RemoteSettings.shared.int(.rewardInvitesPerWeek) }
    /// 兩次邀請之間至少間隔，避免同一週連續兩天都跳。
    static var rewardInviteMinGap: TimeInterval { RemoteSettings.shared.value(.rewardInviteMinGapHours) * 3600 }
    /// 看完一支可以免廣告幾天（可累計）。
    static var rewardAdFreeDays: Int { RemoteSettings.shared.int(.rewardAdFreeDays) }
    /// 累計上限：從現在起最多免廣告幾天。
    static var rewardAdFreeMaxDays: Int { RemoteSettings.shared.int(.rewardAdFreeMaxDays) }

    // MARK: - AdMob 廣告單元 ID

    // 測試單元 ID 是 Google 官方提供的：會顯示測試廣告、不會產生收益，也不會因為自己點擊而被停權。
    // Debug 一律用測試單元 ID；Release 用 AdMob 後台建立的正式單元 ID。
    // 應用程式 ID 在 Build Settings 的 GAD_APPLICATION_ID（Debug／Release 都用正式的，
    // UMP 同意表單要靠它抓後台設定的訊息；不會點到真廣告是靠測試「單元」ID 保證）。
    #if DEBUG
    static let bannerUnitID = "ca-app-pub-3940256099942544/2435281174"
    static let interstitialUnitID = "ca-app-pub-3940256099942544/4411468910"
    static let rewardedUnitID = "ca-app-pub-3940256099942544/1712485313"
    #else
    static let bannerUnitID = "ca-app-pub-8532001331153294/5113558310"
    static let interstitialUnitID = "ca-app-pub-8532001331153294/4100180344"
    static let rewardedUnitID = "ca-app-pub-8532001331153294/2978349567"
    #endif
}
