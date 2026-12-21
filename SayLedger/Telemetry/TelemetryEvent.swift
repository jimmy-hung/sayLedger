import Foundation

/// 所有分析事件的名稱與參數集中在這裡，方便對照 Firebase 後台。
///
/// 規則：事件名稱 ≤ 40 字元、snake_case；參數值只用字串或數字，字串 ≤ 100 字元。
/// 不放原句與品名。商家與金額依需求記錄。
enum TelemetryEvent {
    // 記帳流程
    case captureStarted(source: String)
    case voiceFallback(reason: String)
    case captureParsed(segments: Int, items: Int, hasPayment: Bool, hasSharedTotal: Bool, warnings: [String])
    case typoPrompt(accepted: Bool)
    case comboShown
    case comboApplied(pickedItems: Int)
    case comboSkipped
    case transactionSaved(kind: String, merchant: String, amount: Int, items: Int, payment: String,
                          category: String, usedDefaultPayment: Bool, source: String)
    case captureSaved(segments: Int, items: Int, totalAmount: Int, source: String)
    case draftCorrected(categoryChanges: Int, paymentChanged: Bool, merchantChanged: Bool)
    case captureCancelled(phase: String)

    // 廣告與付費
    case interstitialShown
    case rewardInviteShown
    case rewardInviteResponse(action: String)
    case rewardResult(earned: Bool, source: String)
    case adLoadFailed(format: String, code: Int)
    case removeAdsViewed(source: String)
    case purchaseResult(result: String)
    case restorePurchase(result: String)

    // 其他
    case buttonTap(button: String, screen: String)
    case exportData(format: String)
    case restoreBackup(success: Bool, count: Int)
    case cloudDedupe(removed: Int)

    var name: String {
        switch self {
        case .captureStarted: "capture_started"
        case .voiceFallback: "voice_fallback"
        case .captureParsed: "capture_parsed"
        case .typoPrompt: "typo_prompt"
        case .comboShown: "combo_shown"
        case .comboApplied: "combo_applied"
        case .comboSkipped: "combo_skipped"
        case .transactionSaved: "transaction_saved"
        case .captureSaved: "capture_saved"
        case .draftCorrected: "draft_corrected"
        case .captureCancelled: "capture_cancelled"
        case .interstitialShown: "interstitial_shown"
        case .rewardInviteShown: "reward_invite_shown"
        case .rewardInviteResponse: "reward_invite_response"
        case .rewardResult: "reward_result"
        case .adLoadFailed: "ad_load_failed"
        case .removeAdsViewed: "remove_ads_viewed"
        case .purchaseResult: "purchase_result"
        case .restorePurchase: "restore_purchase"
        case .buttonTap: "button_tap"
        case .exportData: "export_data"
        case .restoreBackup: "restore_backup"
        case .cloudDedupe: "cloud_dedupe"
        }
    }

    var parameters: [String: Any]? {
        switch self {
        case .captureStarted(let source):
            ["source": source]
        case .voiceFallback(let reason):
            ["reason": reason]
        case .captureParsed(let segments, let items, let hasPayment, let hasSharedTotal, let warnings):
            ["segments": segments, "items": items, "has_payment": hasPayment ? 1 : 0,
             "has_shared_total": hasSharedTotal ? 1 : 0, "warnings": warnings.joined(separator: ",").clipped]
        case .typoPrompt(let accepted):
            ["accepted": accepted ? 1 : 0]
        case .comboShown, .comboSkipped, .interstitialShown, .rewardInviteShown:
            nil
        case .comboApplied(let pickedItems):
            ["picked_items": pickedItems]
        case .transactionSaved(let kind, let merchant, let amount, let items, let payment, let category, let usedDefault, let source):
            // value 是 GA4 的保留參數，報表可以直接加總金額
            ["kind": kind, "merchant": merchant.isEmpty ? "(none)" : merchant.clipped, "value": amount,
             "amount": amount, "items": items, "payment": payment.clipped, "category": category.clipped,
             "default_payment": usedDefault ? 1 : 0, "source": source]
        case .captureSaved(let segments, let items, let totalAmount, let source):
            ["segments": segments, "items": items, "total_amount": totalAmount, "source": source]
        case .draftCorrected(let categoryChanges, let paymentChanged, let merchantChanged):
            ["category_changes": categoryChanges, "payment_changed": paymentChanged ? 1 : 0,
             "merchant_changed": merchantChanged ? 1 : 0]
        case .captureCancelled(let phase):
            ["phase": phase]
        case .rewardInviteResponse(let action):
            ["action": action]
        case .rewardResult(let earned, let source):
            ["earned": earned ? 1 : 0, "source": source]
        case .adLoadFailed(let format, let code):
            ["format": format, "code": code]
        case .removeAdsViewed(let source):
            ["source": source]
        case .purchaseResult(let result), .restorePurchase(let result):
            ["result": result]
        case .buttonTap(let button, let screen):
            ["button": button, "screen": screen]
        case .exportData(let format):
            ["format": format]
        case .restoreBackup(let success, let count):
            ["success": success ? 1 : 0, "count": count]
        case .cloudDedupe(let removed):
            ["removed": removed]
        }
    }
}

private extension String {
    /// Firebase 參數字串上限 100 字元。
    var clipped: String { count > 100 ? String(prefix(100)) : self }
}
