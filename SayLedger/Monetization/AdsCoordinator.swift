import SwiftUI

/// 廣告商的抽象。只有 `GoogleAdNetwork.swift` 會 import 廣告 SDK，
/// 之後要換廣告商、寫測試或做 Preview，只需要換掉實作（例如 `NoAdNetwork`）。
protocol AdNetwork: AnyObject {
    /// 取得使用者同意（UMP）、追蹤授權（ATT）並初始化 SDK。回傳是否可以請求廣告。
    func start() async -> Bool
    var isInterstitialReady: Bool { get }
    var isRewardedReady: Bool { get }
    func loadInterstitial() async
    func loadRewarded() async
    /// 顯示全螢幕廣告，等使用者關掉才回來。回傳是否真的有顯示。
    func presentInterstitial() async -> Bool
    /// 顯示獎勵廣告，等使用者關掉才回來。回傳使用者是否看完、拿到獎勵。
    func presentRewarded() async -> Bool
    /// 歐盟等地區依法需要提供「隱私設定」入口。
    var privacyOptionsRequired: Bool { get }
    func presentPrivacyOptions() async
    func bannerHeight(forWidth width: CGFloat) -> CGFloat
    func makeBanner(width: CGFloat) -> AnyView
}

/// 不顯示任何廣告（Preview、測試用）。
final class NoAdNetwork: AdNetwork {
    func start() async -> Bool { false }
    var isInterstitialReady: Bool { false }
    var isRewardedReady: Bool { false }
    func loadInterstitial() async {}
    func loadRewarded() async {}
    func presentInterstitial() async -> Bool { false }
    func presentRewarded() async -> Bool { false }
    var privacyOptionsRequired: Bool { false }
    func presentPrivacyOptions() async {}
    func bannerHeight(forWidth width: CGFloat) -> CGFloat { 0 }
    func makeBanner(width: CGFloat) -> AnyView { AnyView(EmptyView()) }
}

/// 把「規則（AdPolicy）」「權限（EntitlementStore）」「廣告商（AdNetwork）」接起來，畫面只跟這裡打交道。
@Observable
final class AdsCoordinator {
    let policy: AdPolicy
    @ObservationIgnored private let entitlements: EntitlementStore
    @ObservationIgnored private let network: AdNetwork

    /// SDK 初始化完成，而且使用者的同意狀態允許請求廣告。
    private(set) var canRequestAds = false
    private(set) var isRewardedReady = false
    private(set) var isPresenting = false
    /// 控制「看廣告換免廣告」邀請面板。
    var showsRewardInvite = false
    /// 免廣告期限是用時間判斷的，時間經過不會觸發畫面更新；回到前景時遞增，讓畫面重新判斷。
    private var clockTick = 0
    @ObservationIgnored private var startTask: Task<Void, Never>?

    init(policy: AdPolicy, entitlements: EntitlementStore, network: AdNetwork) {
        self.policy = policy
        self.entitlements = entitlements
        self.network = network
    }

    /// 現在是否應該出現廣告：沒買「移除廣告」，也不在免廣告期間。
    var adsEnabled: Bool {
        _ = clockTick
        return entitlements.hasLoaded && !entitlements.hasRemovedAds && !policy.isAdFree
    }
    var showsBanner: Bool { canRequestAds && adsEnabled }
    var privacyOptionsRequired: Bool { canRequestAds && network.privacyOptionsRequired }

    /// App 啟動後呼叫。已購買「移除廣告」的使用者完全不初始化廣告 SDK：省啟動時間，也不會被追蹤。
    func start() async {
        policy.syncClock()
        guard entitlements.hasLoaded, !entitlements.hasRemovedAds else { return }
        if let startTask {
            await startTask.value
            return
        }
        let task = Task {
            canRequestAds = await network.start()
            // UMP 同意流程跑完後，Analytics 的同意模式跟著設定
            Telemetry.applyConsent(canRequestAds: canRequestAds, isRegulatedRegion: network.privacyOptionsRequired)
            await preload()
        }
        startTask = task
        await task.value
    }

    private func preload() async {
        guard canRequestAds, !entitlements.hasRemovedAds else { return }
        await network.loadRewarded()
        isRewardedReady = network.isRewardedReady
        if adsEnabled { await network.loadInterstitial() }
    }

    /// App 回到前景時呼叫。
    func appBecameActive() {
        policy.syncClock()
        clockTick += 1
    }

    /// 新增紀錄後呼叫（由 LedgerStore 通知）。
    func recordsCreated(_ count: Int) {
        policy.recordCreated(count: count)
    }

    /// 記帳面板關閉、回到主畫面時呼叫：這是自然的轉換點，不會打斷正在進行的輸入。
    /// 同一個時機只會出現一種：先看全螢幕廣告是否到期，沒有才考慮邀請看獎勵廣告。
    func captureFlowDidFinish() async {
        policy.syncClock()
        guard canRequestAds, adsEnabled, !isPresenting else { return }

        if policy.shouldShowInterstitial {
            guard network.isInterstitialReady else {
                await network.loadInterstitial()
                return
            }
            // 等記帳面板的關閉動畫結束，避免和 sheet 轉場撞在一起
            try? await Task.sleep(for: .milliseconds(450))
            isPresenting = true
            let shown = await network.presentInterstitial()
            isPresenting = false
            if shown {
                policy.didShowInterstitial()
                Telemetry.log(.interstitialShown)
            }
            await network.loadInterstitial()
            return
        }

        if policy.shouldInviteReward, network.isRewardedReady, policy.canEarnMoreAdFree {
            try? await Task.sleep(for: .milliseconds(450))
            policy.didInviteReward()
            showsRewardInvite = true
            Telemetry.log(.rewardInviteShown)
        }
    }

    /// 使用者主動選擇觀看獎勵廣告（邀請面板或設定頁）。回傳是否拿到獎勵。
    /// - Parameter source: 從哪裡觸發（`reward_invite`、`settings`），分析用。
    @discardableResult
    func watchRewardedAd(source: String) async -> Bool {
        let earned = await playRewardedAd()
        Telemetry.log(.rewardResult(earned: earned, source: source))
        return earned
    }

    private func playRewardedAd() async -> Bool {
        if !canRequestAds { await start() }
        guard canRequestAds, !isPresenting, policy.canEarnMoreAdFree else { return false }
        if !network.isRewardedReady {
            await network.loadRewarded()
            isRewardedReady = network.isRewardedReady
            guard network.isRewardedReady else { return false }
        }
        isPresenting = true
        let earned = await network.presentRewarded()
        isPresenting = false
        if earned { policy.grantReward() }
        await network.loadRewarded()
        isRewardedReady = network.isRewardedReady
        return earned
    }

    func presentPrivacyOptions() async {
        await network.presentPrivacyOptions()
    }

    /// 購買狀態改變時呼叫（買了就不再預載；退款後重新啟用）。
    func entitlementsChanged() async {
        if entitlements.hasRemovedAds { return }
        await start()
    }

    func bannerHeight(forWidth width: CGFloat) -> CGFloat { network.bannerHeight(forWidth: width) }
    func makeBanner(width: CGFloat) -> AnyView { network.makeBanner(width: width) }
}
