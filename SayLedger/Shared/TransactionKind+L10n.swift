import Foundation
import SayLedgerCore

extension TransactionKind {
    /// 介面顯示名稱（依 App 語言）。核心套件的 `displayName` 固定中文，介面一律用這個。
    var localizedName: String {
        switch self {
        case .expense: String(localized: "支出", bundle: .l10n)
        case .income: String(localized: "收入", bundle: .l10n)
        case .transfer: String(localized: "轉帳", bundle: .l10n)
        }
    }
}
