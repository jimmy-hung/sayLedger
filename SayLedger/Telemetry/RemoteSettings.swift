import FirebaseRemoteConfig
import Foundation

/// 遠端參數（Firebase Remote Config）。目前用來調整廣告頻率，不用送審就能改。
///
/// - 預設值就是 App 內寫死的值：後台沒設定、沒網路、或沒有 Firebase 設定檔時，行為和原本完全一樣。
/// - 啟動時先套用「上次已抓到並啟用」的值，同時在背景抓新值；新值下次讀取時生效。
/// - 讀取端（`MonetizationConfig`）可能在任何執行緒，所以用鎖保護的快照，不直接碰 SDK。
/// - 每個值都有合理範圍，後台填錯（例如 0 或負數）時退回預設值。
nonisolated final class RemoteSettings: @unchecked Sendable {
    static let shared = RemoteSettings()

    enum Key: String, CaseIterable {
        case interstitialDailyThreshold = "interstitial_daily_threshold"
        case interstitialDailyCap = "interstitial_daily_cap"
        case interstitialMinIntervalSeconds = "interstitial_min_interval_seconds"
        case rewardInvitesPerWeek = "reward_invites_per_week"
        case rewardInviteMinGapHours = "reward_invite_min_gap_hours"
        case rewardAdFreeDays = "reward_ad_free_days"
        case rewardAdFreeMaxDays = "reward_ad_free_max_days"

        /// App 內建的預設值（等於原本寫死的值）。
        var defaultValue: Double {
            switch self {
            case .interstitialDailyThreshold: 5
            case .interstitialDailyCap: 2
            case .interstitialMinIntervalSeconds: 180
            case .rewardInvitesPerWeek: 2
            case .rewardInviteMinGapHours: 48
            case .rewardAdFreeDays: 2
            case .rewardAdFreeMaxDays: 7
            }
        }

        /// 允許的範圍，超出就用預設值。
        var allowedRange: ClosedRange<Double> {
            switch self {
            case .interstitialDailyThreshold: 1...100
            case .interstitialDailyCap: 0...20
            case .interstitialMinIntervalSeconds: 30...86_400
            case .rewardInvitesPerWeek: 0...14
            case .rewardInviteMinGapHours: 1...24 * 14
            case .rewardAdFreeDays: 1...30
            case .rewardAdFreeMaxDays: 1...90
            }
        }
    }

    private let lock = NSLock()
    private var values: [Key: Double] = [:]

    func value(_ key: Key) -> Double {
        lock.lock()
        defer { lock.unlock() }
        guard let value = values[key], key.allowedRange.contains(value) else { return key.defaultValue }
        return value
    }

    func int(_ key: Key) -> Int { Int(value(key)) }

    @MainActor
    func start() {
        let config = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0   // 開發時每次啟動都抓，方便測試
        #endif
        config.configSettings = settings
        config.setDefaults(Dictionary(uniqueKeysWithValues: Key.allCases.map { ($0.rawValue, NSNumber(value: $0.defaultValue)) }))
        takeSnapshot(of: config)
        Task { @MainActor in
            do {
                _ = try await config.fetchAndActivate()
                self.takeSnapshot(of: config)
            } catch {
                // 沒網路或被節流：沿用上次的值，不算錯誤
            }
        }
    }

    @MainActor
    private func takeSnapshot(of config: RemoteConfig) {
        var snapshot: [Key: Double] = [:]
        for key in Key.allCases {
            snapshot[key] = config.configValue(forKey: key.rawValue).numberValue.doubleValue
        }
        lock.lock()
        values = snapshot
        lock.unlock()
    }
}
