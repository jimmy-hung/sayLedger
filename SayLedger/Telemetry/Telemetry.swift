import FirebaseAnalytics
import FirebaseCore
import FirebaseCrashlytics
import FirebasePerformance
import StoreKit

/// 分析（Analytics）、錯誤回報（Crashlytics）與效能（Performance）的唯一入口。
///
/// 整個 App 只有 `Telemetry/` 裡的檔案 import Firebase；畫面與資料層只呼叫這裡，
/// 之後要換工具或關掉某個模組，只需要改這一層。
///
/// 隱私原則：
/// - 不送記帳內容：原句、品名、商家、金額、帳戶名稱、自訂分類名稱。
/// - 不設定使用者 ID，維持匿名。
/// - Info.plist 關閉「廣告個人化訊號」，分析資料不會被拿去投放廣告。
/// - 使用者可在「我的 › 分析與錯誤回報」關閉。
enum Telemetry {
    /// 找不到 `GoogleService-Info.plist`（例如 Xcode Cloud 沒設定）時不啟動，所有呼叫都變成 no-op，App 照常運作。
    private(set) static var isConfigured = false

    /// App 啟動時、建立資料庫之前呼叫，啟動期間的當機才收得到。
    static func configure() {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
        isConfigured = true
        applyCollectionPreference()
        RemoteSettings.shared.start()
    }

    static var isCollectionEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.analyticsEnabled) as? Bool ?? true
    }

    /// 依設定頁的開關啟用或停用收集。Debug 一律不上傳當機紀錄，避免開發中的當機混進正式數據。
    static func applyCollectionPreference() {
        guard isConfigured else { return }
        let enabled = isCollectionEnabled
        Analytics.setAnalyticsCollectionEnabled(enabled)
        #if DEBUG
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(false)
        Performance.sharedInstance().isDataCollectionEnabled = false
        #else
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(enabled)
        Performance.sharedInstance().isDataCollectionEnabled = enabled
        #endif
    }

    // MARK: - 效能

    /// 量測一段同步工作的耗時（Performance 自訂 trace）。
    /// 啟動時間、畫面卡頓、網路請求由 SDK 自動收集，這裡只量 App 自己的關鍵流程。
    static func measure<T>(_ name: String, _ work: (PerfTrace) throws -> T) rethrows -> T {
        let trace = startTrace(name)
        defer { trace.stop() }
        return try work(trace)
    }

    /// 開始一段跨越多個呼叫的量測（例如語音聆聽），記得呼叫 `stop()`。
    static func startTrace(_ name: String) -> PerfTrace {
        PerfTrace(trace: isConfigured ? Performance.startTrace(name: name) : nil)
    }

    // MARK: - 事件

    static func log(_ event: TelemetryEvent) {
        guard isConfigured else { return }
        Analytics.logEvent(event.name, parameters: event.parameters)
    }

    /// 按鈕點擊次數：用來比較哪個功能比較常被使用。
    static func tap(_ button: String, screen: String) {
        log(.buttonTap(button: button, screen: screen))
    }

    /// SwiftUI 不會自動記錄畫面瀏覽，切換分頁時手動記錄。
    static func screen(_ name: String) {
        guard isConfigured else { return }
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [AnalyticsParameterScreenName: name])
    }

    /// StoreKit 2 的購買（Firebase 13 起支援 `StoreKit.Transaction`）。
    static func logPurchase(_ transaction: StoreKit.Transaction) {
        guard isConfigured else { return }
        Analytics.logTransaction(transaction)
    }

    // MARK: - 錯誤

    /// 非致命錯誤：不會讓 App 當掉，但想知道發生頻率（例如存檔失敗、購買失敗）。
    static func record(_ error: Error, context: String) {
        guard isConfigured else { return }
        Crashlytics.crashlytics().record(error: error, userInfo: ["context": context])
    }

    /// 留在當機紀錄裡的麵包屑（不含使用者內容）。
    static func breadcrumb(_ message: String) {
        guard isConfigured else { return }
        Crashlytics.crashlytics().log(message)
    }

    // MARK: - 同意

    /// 依 AdMob 的 UMP 同意結果設定 Analytics 的同意模式。
    ///
    /// - 不在受規範地區（UMP 不需要隱私選項）：全部同意。
    /// - 受規範地區（歐盟等）：分析儲存依「是否可以請求廣告」決定；廣告相關一律拒絕，
    ///   分析資料不用於廣告，也符合 App 對使用者「記帳內容不會用於廣告」的承諾。
    static func applyConsent(canRequestAds: Bool, isRegulatedRegion: Bool) {
        guard isConfigured else { return }
        let analytics: ConsentStatus = (!isRegulatedRegion || canRequestAds) ? .granted : .denied
        let ads: ConsentStatus = isRegulatedRegion ? .denied : .granted
        Analytics.setConsent([
            .analyticsStorage: analytics,
            .adStorage: ads,
            .adUserData: ads,
            .adPersonalization: .denied
        ])
    }
}

/// Performance trace 的包裝：Firebase 沒啟動時所有操作都是 no-op，重複 stop 也安全。
final class PerfTrace {
    private var trace: Trace?

    fileprivate init(trace: Trace?) {
        self.trace = trace
    }

    /// 數值指標（例如品項數）。
    func set(_ metric: String, _ value: Int) {
        trace?.setValue(Int64(value), forMetric: metric)
    }

    /// 分類屬性（例如 `source` = voice）。值不可含使用者內容。
    func set(_ attribute: String, _ value: String) {
        trace?.setValue(value, forAttribute: attribute)
    }

    func stop() {
        trace?.stop()
        trace = nil
    }
}
