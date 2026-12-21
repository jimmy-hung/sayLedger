import StoreKit

/// 付費權限（StoreKit 2）。
///
/// 是否已購買「移除廣告」一律以 StoreKit 的交易為準，不另外記在 UserDefaults：
/// StoreKit 2 的交易在裝置上驗證簽章（JWS），不需要自己的伺服器，也比較難被竄改；
/// 換手機用「恢復購買」就能拿回。
@Observable
final class EntitlementStore {
    private(set) var hasRemovedAds = false
    private(set) var removeAdsProduct: Product?
    /// 第一次查詢完成前為 false，避免畫面先閃一下廣告再消失。
    private(set) var hasLoaded = false
    var message: String?

    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init() {
        // 監聽 App 外完成的交易：家長同意、退款、在其他裝置購買、App Store 的優惠碼等。
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
    }

    /// 從目前有效的交易重新計算權限（退款的交易不會出現在 currentEntitlements 裡）。
    func refresh() async {
        var purchased = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == MonetizationConfig.removeAdsProductID, transaction.revocationDate == nil {
                purchased = true
            }
        }
        hasRemovedAds = purchased
        hasLoaded = true
    }

    func loadProducts() async {
        guard removeAdsProduct == nil else { return }
        do {
            removeAdsProduct = try await Product.products(for: [MonetizationConfig.removeAdsProductID]).first
        } catch {
            Telemetry.record(error, context: "load_products")
            message = String(localized: "暫時無法取得商品資訊，請稍後再試。", bundle: .l10n)
        }
    }

    /// 處理 SwiftUI `@Environment(\.purchase)` 回傳的結果。
    func handle(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                Telemetry.logPurchase(transaction)
                Telemetry.log(.purchaseResult(result: "success"))
                await transaction.finish()
                await refresh()
            case .unverified:
                Telemetry.log(.purchaseResult(result: "unverified"))
                message = String(localized: "無法驗證這筆購買，請稍後用「恢復購買」再試一次。", bundle: .l10n)
            }
        case .pending:
            Telemetry.log(.purchaseResult(result: "pending"))
            message = String(localized: "購買等待確認中（例如家長同意），完成後會自動解鎖。", bundle: .l10n)
        case .userCancelled:
            Telemetry.log(.purchaseResult(result: "cancelled"))
        @unknown default:
            break
        }
    }

    /// 恢復購買：向 App Store 同步這個 Apple 帳號的交易。
    func restore() async {
        do {
            try await AppStore.sync()
            await refresh()
            Telemetry.log(.restorePurchase(result: hasRemovedAds ? "restored" : "nothing"))
            message = hasRemovedAds
                ? String(localized: "已恢復「移除廣告」。", bundle: .l10n)
                : String(localized: "這個 Apple 帳號沒有可恢復的購買。", bundle: .l10n)
        } catch {
            Telemetry.log(.restorePurchase(result: "failed"))
            Telemetry.record(error, context: "restore_purchase")
            message = String(localized: "恢復購買失敗：\(error.localizedDescription)", bundle: .l10n)
        }
    }
}
