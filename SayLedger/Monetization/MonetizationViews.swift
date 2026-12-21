import StoreKit
import SwiftUI

// MARK: - 橫幅

/// 放在畫面底部的橫幅位置。已購買移除廣告、免廣告期間、或使用者不同意時完全不佔空間。
struct AdBannerSlot: View {
    @Environment(AdsCoordinator.self) var ads
    @State private var width: CGFloat = 0

    var body: some View {
        if ads.showsBanner {
            Color.clear
                .frame(height: width > 0 ? ads.bannerHeight(forWidth: width) : 0)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .overlay {
                    if width > 0 {
                        ads.makeBanner(width: width)
                            // 寬度改變（例如旋轉、分割畫面）時重建橫幅
                            .id(width)
                    }
                }
                .background(.bar)
        }
    }
}

// MARK: - 獎勵廣告邀請

/// 記完帳後偶爾跳出的邀請：由使用者自己決定要不要看（AdMob 規定獎勵廣告必須是使用者主動選擇）。
struct RewardInviteSheet: View {
    @Environment(AdsCoordinator.self) var ads
    @Environment(ToastCenter.self) var toast
    @Environment(\.dismiss) var dismiss
    @State private var isWorking = false
    @State private var showsPaywall = false

    var body: some View {
        VStack(spacing: 16) {
            MascotView(mood: .happy, size: 110)
            VStack(spacing: 6) {
                Text("看一支短廣告，送你 \(MonetizationConfig.rewardAdFreeDays) 天免廣告！")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text("免廣告天數可以累計，最多 \(MonetizationConfig.rewardAdFreeMaxDays) 天。之後也可以到「我的 › 免廣告」自己領。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Telemetry.log(.rewardInviteResponse(action: "watch"))
                Task { await watch() }
            } label: {
                Group {
                    if isWorking { ProgressView() } else { Text("觀看廣告") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isWorking)

            HStack {
                Button("下次再說") {
                    Telemetry.log(.rewardInviteResponse(action: "later"))
                    dismiss()
                }
                Spacer()
                Button("付費永久移除廣告") {
                    Telemetry.log(.rewardInviteResponse(action: "paywall"))
                    showsPaywall = true
                }
            }
            .font(.subheadline)
        }
        .padding(24)
        .presentationDetents([.height(400)])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsPaywall) { RemoveAdsView(source: "reward_invite") }
    }

    private func watch() async {
        isWorking = true
        // 先收起面板，廣告才不會疊在 sheet 上
        dismiss()
        try? await Task.sleep(for: .milliseconds(400))
        let earned = await ads.watchRewardedAd(source: "reward_invite")
        isWorking = false
        if earned {
            toast.show(String(localized: "已免廣告 \(MonetizationConfig.rewardAdFreeDays) 天，謝謝支持！", bundle: .l10n), mood: .happy)
        } else {
            toast.show(String(localized: "廣告暫時無法播放，晚點再試試。", bundle: .l10n), mood: .confused)
        }
    }
}

// MARK: - 移除廣告（內購）

struct RemoveAdsView: View {
    /// 從哪裡打開（`reward_invite`、`settings`），分析用。
    let source: String
    @Environment(EntitlementStore.self) var entitlements
    @Environment(\.purchase) var purchase
    @Environment(\.dismiss) var dismiss
    @State private var isPurchasing = false
    @State private var isRestoring = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    MascotView(mood: entitlements.hasRemovedAds ? .happy : .idle, size: 130)
                        .padding(.top, 8)
                    Text(entitlements.hasRemovedAds ? "已經移除廣告了，謝謝支持！" : "移除廣告")
                        .font(.title.bold())
                        .foregroundStyle(Theme.ink)

                    Card {
                        benefit("nosign", String(localized: "永久移除所有廣告", bundle: .l10n),
                                String(localized: "橫幅、全螢幕廣告都不再出現，也不會再跳出看廣告的邀請。", bundle: .l10n))
                        benefit("infinity", String(localized: "一次購買，永久有效", bundle: .l10n), String(localized: "不是訂閱，不會每月扣款。", bundle: .l10n))
                        benefit("arrow.clockwise", String(localized: "換手機也能恢復", bundle: .l10n),
                                String(localized: "用同一個 Apple 帳號按「恢復購買」即可。", bundle: .l10n))
                        benefit("heart", String(localized: "支持開發者", bundle: .l10n), String(localized: "讓隨口記可以持續更新。", bundle: .l10n))
                    }

                    if !entitlements.hasRemovedAds {
                        purchaseButton
                        Button(isRestoring ? "恢復中…" : "恢復購買") {
                            Task {
                                isRestoring = true
                                await entitlements.restore()
                                isRestoring = false
                            }
                        }
                        .disabled(isRestoring)
                    }

                    Text("付款會透過你的 Apple 帳號完成。")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(20)
            }
            .themedScreen()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉", systemImage: "xmark") { dismiss() }
                }
            }
            .task {
                Telemetry.log(.removeAdsViewed(source: source))
                await entitlements.loadProducts()
            }
            .alert("移除廣告", isPresented: Binding(
                get: { entitlements.message != nil },
                set: { if !$0 { entitlements.message = nil } }
            )) {
                Button("好") { entitlements.message = nil }
            } message: {
                Text(entitlements.message ?? "")
            }
        }
    }

    @ViewBuilder
    private var purchaseButton: some View {
        if let product = entitlements.removeAdsProduct {
            Button {
                Task {
                    isPurchasing = true
                    defer { isPurchasing = false }
                    do {
                        let result = try await purchase(product)
                        await entitlements.handle(result)
                    } catch {
                        Telemetry.log(.purchaseResult(result: "failed"))
                        Telemetry.record(error, context: "purchase")
                        entitlements.message = String(localized: "購買失敗：\(error.localizedDescription)", bundle: .l10n)
                    }
                }
            } label: {
                Group {
                    if isPurchasing { ProgressView() } else { Text("\(product.displayPrice) 永久移除廣告") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isPurchasing)
        } else {
            ProgressView("讀取價格中…")
        }
    }

    private func benefit(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.primary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

// MARK: - 設定頁「免廣告」區塊

struct AdFreeSettingsSection: View {
    @Environment(AdsCoordinator.self) var ads
    @Environment(EntitlementStore.self) var entitlements
    @Environment(ToastCenter.self) var toast
    @State private var isWatching = false
    @State private var showsPaywall = false

    var body: some View {
        Section {
            if entitlements.hasRemovedAds {
                Label("已購買「移除廣告」，永久沒有廣告", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Theme.success)
            } else {
                // 每分鐘更新剩餘時間
                TimelineView(.everyMinute) { _ in
                    LabeledContent("目前狀態", value: statusText)
                }
                Button {
                    Telemetry.tap("watch_reward_ad", screen: "settings")
                    Task { await watch() }
                } label: {
                    HStack {
                        Label("看廣告，免廣告 \(MonetizationConfig.rewardAdFreeDays) 天", systemImage: "play.rectangle")
                        Spacer()
                        if isWatching { ProgressView() }
                    }
                }
                .disabled(isWatching || !ads.policy.canEarnMoreAdFree)

                Button {
                    Telemetry.tap("remove_ads", screen: "settings")
                    showsPaywall = true
                } label: {
                    Label(removeAdsTitle, systemImage: "nosign")
                }
                Button {
                    Telemetry.tap("restore_purchase", screen: "settings")
                    Task { await entitlements.restore() }
                } label: {
                    Label("恢復購買", systemImage: "arrow.clockwise")
                }
            }
            if ads.privacyOptionsRequired {
                Button {
                    Telemetry.tap("ad_privacy_options", screen: "settings")
                    Task { await ads.presentPrivacyOptions() }
                } label: {
                    Label("廣告隱私設定", systemImage: "hand.raised")
                }
            }
        } header: {
            Text("免廣告")
        } footer: {
            if !entitlements.hasRemovedAds {
                Text(footerText)
            }
        }
        .sheet(isPresented: $showsPaywall) { RemoveAdsView(source: "settings") }
        .task { await entitlements.loadProducts() }
        .alert("移除廣告", isPresented: Binding(
            get: { entitlements.message != nil && !showsPaywall },
            set: { if !$0 { entitlements.message = nil } }
        )) {
            Button("好") { entitlements.message = nil }
        } message: {
            Text(entitlements.message ?? "")
        }
    }

    private var removeAdsTitle: String {
        if let price = entitlements.removeAdsProduct?.displayPrice {
            return String(localized: "付費永久移除廣告（\(price)）", bundle: .l10n)
        }
        return String(localized: "付費永久移除廣告", bundle: .l10n)
    }

    private var statusText: String {
        let remaining = ads.policy.adFreeRemaining
        guard remaining > 0 else { return String(localized: "會顯示廣告", bundle: .l10n) }
        let hours = Int(remaining / 3_600)
        return hours >= 24
            ? String(localized: "免廣告剩 \(hours / 24) 天 \(hours % 24) 小時", bundle: .l10n)
            : String(localized: "免廣告剩 \(max(1, hours)) 小時", bundle: .l10n)
    }

    private var footerText: String {
        if !ads.policy.canEarnMoreAdFree {
            return String(localized: "免廣告已累計到上限（\(MonetizationConfig.rewardAdFreeMaxDays) 天），用掉一些再來領吧。", bundle: .l10n)
        }
        let days = MonetizationConfig.rewardAdFreeDays
        let maxDays = MonetizationConfig.rewardAdFreeMaxDays
        return String(localized: "每看一支可以多 \(days) 天，最多累計 \(maxDays) 天。你的記帳內容不會用於廣告。", bundle: .l10n)
    }

    private func watch() async {
        isWatching = true
        let earned = await ads.watchRewardedAd(source: "settings")
        isWatching = false
        if earned {
            toast.show(String(localized: "已免廣告 \(MonetizationConfig.rewardAdFreeDays) 天，謝謝支持！", bundle: .l10n), mood: .happy)
        } else {
            toast.show(String(localized: "廣告暫時無法播放，晚點再試試。", bundle: .l10n), mood: .confused)
        }
    }
}
