import Foundation

/// 廣告「什麼時候可以出現」的規則與計數，全部存在本機。
///
/// 不碰任何廣告 SDK：規則是純邏輯，方便單獨測試，也方便之後換廣告商。
/// 讀取用的屬性都沒有副作用（SwiftUI 的 body 會讀它們），只有 `func` 會改狀態。
@Observable
final class AdPolicy {
    private enum Key {
        static let adFreeUntil = "ads.adFreeUntil"
        static let lastSeenNow = "ads.lastSeenNow"
        static let dayStamp = "ads.dayStamp"
        static let createdToday = "ads.createdToday"
        static let interstitialsToday = "ads.interstitialsToday"
        static let lastInterstitialAt = "ads.lastInterstitialAt"
        static let inviteDates = "ads.inviteDates"
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let clock: () -> Date

    /// 免廣告到什麼時候（看獎勵廣告累計）。
    private(set) var adFreeUntil: Date?
    @ObservationIgnored private var lastSeenNow: Date
    @ObservationIgnored private var dayStamp: Int
    @ObservationIgnored private var createdToday: Int
    @ObservationIgnored private var interstitialsToday: Int
    @ObservationIgnored private var lastInterstitialAt: Date?
    @ObservationIgnored private var inviteDates: [Date]

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current, clock: @escaping () -> Date = { Date() }) {
        self.defaults = defaults
        self.calendar = calendar
        self.clock = clock
        adFreeUntil = defaults.object(forKey: Key.adFreeUntil) as? Date
        lastSeenNow = defaults.object(forKey: Key.lastSeenNow) as? Date ?? .distantPast
        dayStamp = defaults.integer(forKey: Key.dayStamp)
        createdToday = defaults.integer(forKey: Key.createdToday)
        interstitialsToday = defaults.integer(forKey: Key.interstitialsToday)
        lastInterstitialAt = defaults.object(forKey: Key.lastInterstitialAt) as? Date
        inviteDates = defaults.array(forKey: Key.inviteDates) as? [Date] ?? []
    }

    // MARK: - 時間

    private func stamp(of date: Date) -> Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return (comps.year ?? 0) * 10_000 + (comps.month ?? 0) * 100 + (comps.day ?? 0)
    }

    /// App 啟動、回到前景、以及每次要改狀態前呼叫：處理使用者把手機時間往回調的情況。
    ///
    /// 免廣告期限記在本機，把時間往回調就能延長。偵測到時間倒退時，
    /// 以上次看到的時間算出「剩餘時長」，再從新的現在重新起算：剩多少還多少，調時間拿不到額外天數。
    @discardableResult
    func syncClock() -> Date {
        let current = clock()
        if current < lastSeenNow.addingTimeInterval(-60), let until = adFreeUntil {
            let remaining = max(0, until.timeIntervalSince(lastSeenNow))
            adFreeUntil = current.addingTimeInterval(remaining)
            defaults.set(adFreeUntil, forKey: Key.adFreeUntil)
        }
        lastSeenNow = current
        defaults.set(current, forKey: Key.lastSeenNow)

        let today = stamp(of: current)
        if today != dayStamp {
            dayStamp = today
            createdToday = 0
            interstitialsToday = 0
            defaults.set(today, forKey: Key.dayStamp)
            defaults.set(0, forKey: Key.createdToday)
            defaults.set(0, forKey: Key.interstitialsToday)
        }
        return current
    }

    // MARK: - 免廣告

    var isAdFree: Bool { adFreeRemaining > 0 }

    /// 剩餘免廣告時間（秒），沒有則為 0。
    var adFreeRemaining: TimeInterval {
        guard let adFreeUntil else { return 0 }
        return max(0, adFreeUntil.timeIntervalSince(clock()))
    }

    private var maxAdFree: TimeInterval { TimeInterval(MonetizationConfig.rewardAdFreeMaxDays) * 86_400 }

    /// 還能不能再累計（離上限超過 1 小時才算可以，避免看完只加幾分鐘）。
    var canEarnMoreAdFree: Bool { adFreeRemaining < maxAdFree - 3_600 }

    /// 看完獎勵廣告：從「現在或目前到期日（取較晚者）」往後加天數，總長不超過上限。
    func grantReward(days: Int = MonetizationConfig.rewardAdFreeDays) {
        let current = syncClock()
        let base = max(current, adFreeUntil ?? current)
        let extended = base.addingTimeInterval(TimeInterval(days) * 86_400)
        adFreeUntil = min(extended, current.addingTimeInterval(maxAdFree))
        defaults.set(adFreeUntil, forKey: Key.adFreeUntil)
    }

    // MARK: - 全螢幕廣告

    /// 新增紀錄時呼叫（刪除不會減少，避免刪了再記就能重複觸發）。
    func recordCreated(count: Int) {
        guard count > 0 else { return }
        syncClock()
        createdToday += count
        defaults.set(createdToday, forKey: Key.createdToday)
    }

    var shouldShowInterstitial: Bool {
        let current = clock()
        let isToday = stamp(of: current) == dayStamp
        let created = isToday ? createdToday : 0
        let shown = isToday ? interstitialsToday : 0
        guard !isAdFree,
              created >= MonetizationConfig.interstitialDailyThreshold,
              shown < MonetizationConfig.interstitialDailyCap else { return false }
        guard let last = lastInterstitialAt else { return true }
        return current.timeIntervalSince(last) >= MonetizationConfig.interstitialMinInterval
    }

    func didShowInterstitial() {
        let current = syncClock()
        interstitialsToday += 1
        lastInterstitialAt = current
        defaults.set(interstitialsToday, forKey: Key.interstitialsToday)
        defaults.set(current, forKey: Key.lastInterstitialAt)
    }

    // MARK: - 獎勵廣告邀請

    /// 最近 7 天內跳出邀請的次數未達上限、距離上次夠久、而且目前不在免廣告期間。
    var shouldInviteReward: Bool {
        let current = clock()
        guard !isAdFree else { return false }
        let weekAgo = current.addingTimeInterval(-7 * 86_400)
        let recent = inviteDates.filter { $0 > weekAgo && $0 <= current }
        guard recent.count < MonetizationConfig.rewardInvitesPerWeek else { return false }
        guard let last = recent.max() else { return true }
        return current.timeIntervalSince(last) >= MonetizationConfig.rewardInviteMinGap
    }

    func didInviteReward() {
        let current = syncClock()
        let weekAgo = current.addingTimeInterval(-7 * 86_400)
        inviteDates = inviteDates.filter { $0 > weekAgo && $0 <= current } + [current]
        defaults.set(inviteDates, forKey: Key.inviteDates)
    }
}
