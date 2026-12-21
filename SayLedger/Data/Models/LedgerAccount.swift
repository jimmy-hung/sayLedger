import Foundation
import SayLedgerCore
import SwiftData

enum AccountKind: String, CaseIterable, Identifiable {
    case cash
    case bank
    case eWallet = "e_wallet"
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cash: String(localized: "現金", bundle: .l10n)
        case .bank: String(localized: "銀行", bundle: .l10n)
        case .eWallet: String(localized: "電子支付", bundle: .l10n)
        case .other: String(localized: "其他", bundle: .l10n)
        }
    }

    var symbol: String {
        switch self {
        case .cash: "banknote"
        case .bank: "building.columns"
        case .eWallet: "iphone"
        case .other: "creditcard"
        }
    }

    /// 自動新增付款方式時，依名稱猜類型。
    static func guess(from name: String) -> AccountKind {
        let cashNames = DefaultNames.aliases(of: DefaultNames.cash)
        if cashNames.contains(where: { name.localizedCaseInsensitiveContains($0) }) { return .cash }
        if name.contains("銀行") || name.contains("帳戶") || name.localizedCaseInsensitiveContains("bank") { return .bank }
        if name.contains("支付") || name.localizedCaseInsensitiveContains("pay") || name.localizedCaseInsensitiveContains("wallet") {
            return .eWallet
        }
        return .other
    }
}

/// 帳戶／付款方式。
@Model
final class LedgerAccount {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = AccountKind.cash.rawValue
    var colorHex: String = "#3B82F6"
    var initialBalance: Int = 0
    /// 是否計入淨資產。語音自動新增的付款方式預設不計入，避免初始餘額 0 讓淨資產失真。
    var includeInTotal: Bool = true
    var isAutoCreated: Bool = false
    var sortOrder: Int = 0
    var archived: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \LedgerTransaction.account)
    var outgoing: [LedgerTransaction]? = []

    @Relationship(deleteRule: .nullify, inverse: \LedgerTransaction.toAccount)
    var incoming: [LedgerTransaction]? = []

    init(name: String, kind: AccountKind, colorHex: String = "#3B82F6", sortOrder: Int = 0) {
        self.name = name
        self.kindRaw = kind.rawValue
        self.colorHex = colorHex
        self.sortOrder = sortOrder
    }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    /// 餘額 = 初始 + 收入 − 支出 + 轉入 − 轉出（不含回收桶）。
    var balance: Int {
        var total = initialBalance
        for transaction in outgoing ?? [] where transaction.deletedAt == nil {
            switch transaction.kind {
            case .income: total += transaction.amount
            case .expense, .transfer: total -= transaction.amount
            }
        }
        for transaction in incoming ?? [] where transaction.deletedAt == nil && transaction.kind == .transfer {
            total += transaction.amount
        }
        return total
    }

    var activeTransactionCount: Int {
        (outgoing ?? []).filter { $0.deletedAt == nil }.count + (incoming ?? []).filter { $0.deletedAt == nil }.count
    }
}
