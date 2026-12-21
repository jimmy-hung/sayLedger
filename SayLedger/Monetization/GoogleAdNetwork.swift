#if DEBUG
import AdSupport
#endif
import AppTrackingTransparency
// @preconcurrency：Google 的 SDK 還在逐步補上 Swift 6 並行標註。
// 它的回呼都保證在主執行緒，這裡的型別也只在主執行緒使用。
@preconcurrency import GoogleMobileAds
import SwiftUI
@preconcurrency import UserMessagingPlatform

/// AdMob 實作。整個 App 只有這個檔案 import 廣告 SDK。
final class GoogleAdNetwork: NSObject, AdNetwork {
    private var interstitial: InterstitialAd?
    private var rewarded: RewardedAd?
    private var isLoadingInterstitial = false
    private var isLoadingRewarded = false
    private var started = false
    private var dismissal: CheckedContinuation<Void, Never>?

    // MARK: - 啟動

    func start() async -> Bool {
        if started { return ConsentInformation.shared.canRequestAds }

        // 1. 每次啟動都要更新同意狀態；需要時（例如歐盟使用者）會跳出 Google 的同意表單
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
        } catch {
            // 同意流程失敗（例如沒網路）時，沿用上次取得的同意狀態判斷
        }
        guard ConsentInformation.shared.canRequestAds else { return false }

        // 2. iOS 的追蹤授權（ATT）。拒絕也可以照常顯示廣告，只是不會個人化
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        #if DEBUG
        // 開發用：印出 IDFA，貼到 AdMob › 設定 › 測試裝置，這台手機跑 Release／TestFlight 也只會拿到測試廣告。
        // 追蹤授權沒有「允許」時會是全 0。
        print("[Ads] IDFA（貼到 AdMob 測試裝置）：\(ASIdentifierManager.shared().advertisingIdentifier.uuidString)")
        #endif

        // 3. 初始化 SDK
        // 等初始化（含中介轉接器）完成再回傳，之後的預載才不會搶在 SDK 準備好之前
        _ = await MobileAds.shared.start()
        started = true
        return true
    }

    // MARK: - 全螢幕（插頁式）

    var isInterstitialReady: Bool { interstitial != nil }

    func loadInterstitial() async {
        guard started, interstitial == nil, !isLoadingInterstitial else { return }
        isLoadingInterstitial = true
        defer { isLoadingInterstitial = false }
        do {
            let ad = try await InterstitialAd.load(with: MonetizationConfig.interstitialUnitID, request: Request())
            ad.fullScreenContentDelegate = self
            interstitial = ad
        } catch {
            interstitial = nil
            // 無填充、沒網路很常見，只記錯誤碼到 Analytics，不送 Crashlytics 以免淹沒真正的錯誤
            Telemetry.log(.adLoadFailed(format: "interstitial", code: (error as NSError).code))
        }
    }

    func presentInterstitial() async -> Bool {
        guard let ad = interstitial, let root = Self.topViewController() else { return false }
        interstitial = nil
        await withCheckedContinuation { continuation in
            dismissal = continuation
            ad.present(from: root)
        }
        return true
    }

    // MARK: - 獎勵廣告

    var isRewardedReady: Bool { rewarded != nil }

    func loadRewarded() async {
        guard started, rewarded == nil, !isLoadingRewarded else { return }
        isLoadingRewarded = true
        defer { isLoadingRewarded = false }
        do {
            let ad = try await RewardedAd.load(with: MonetizationConfig.rewardedUnitID, request: Request())
            ad.fullScreenContentDelegate = self
            rewarded = ad
        } catch {
            rewarded = nil
            Telemetry.log(.adLoadFailed(format: "rewarded", code: (error as NSError).code))
        }
    }

    func presentRewarded() async -> Bool {
        guard let ad = rewarded, let root = Self.topViewController() else { return false }
        rewarded = nil
        let reward = RewardFlag()
        await withCheckedContinuation { continuation in
            dismissal = continuation
            ad.present(from: root) {
                reward.earned = true
            }
        }
        return reward.earned
    }

    // MARK: - 隱私設定

    var privacyOptionsRequired: Bool {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    func presentPrivacyOptions() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
    }

    // MARK: - 橫幅

    func bannerHeight(forWidth width: CGFloat) -> CGFloat {
        largeAnchoredAdaptiveBanner(width: width).size.height
    }

    func makeBanner(width: CGFloat) -> AnyView {
        AnyView(BannerAdView(width: width))
    }

    // MARK: - 工具

    private func finishPresentation() {
        dismissal?.resume()
        dismissal = nil
    }

    /// 目前最上層的畫面（全螢幕廣告要從這裡 present，才不會被 sheet 擋住）。
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

extension GoogleAdNetwork: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        finishPresentation()
    }

    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        finishPresentation()
    }
}

/// 獎勵回呼可能被標成 @Sendable，用一個參考型別記錄結果（只在主執行緒讀寫）。
nonisolated private final class RewardFlag: @unchecked Sendable {
    var earned = false
}

/// AdMob 的錨定自動調整橫幅。
private struct BannerAdView: UIViewRepresentable {
    let width: CGFloat

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: largeAnchoredAdaptiveBanner(width: width))
        banner.adUnitID = MonetizationConfig.bannerUnitID
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}
}
