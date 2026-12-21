import Foundation
import SayLedgerCore
import SwiftData

/// 一筆交易。同一次消費拆出的多品項共用 `groupID`。
///
/// CloudKit 相容規則：所有屬性都有預設值、關聯都是 optional、不使用 `.unique`。
/// 之後開啟 iCloud 同步時不需要改 schema。
@Model
final class LedgerTransaction {
    #Index<LedgerTransaction>([\.dayKey], [\.groupID])

    var id: UUID = UUID()
    var kindRaw: String = TransactionKind.expense.rawValue
    /// 新台幣元，正整數；方向由 kind 決定。數量 > 1 時是總額。
    var amount: Int = 0
    var quantity: Int = 1
    /// 由總額分配出來的金額（介面標示「分配金額，可修改」）。使用者改過金額就清掉。
    var isAllocatedAmount: Bool = false
    /// yyyyMMdd
    var dayKey: Int = 0
    var itemName: String = ""
    var merchant: String = ""
    var memo: String = ""
    var groupID: UUID?
    var sourceRaw: String = TransactionSource.manual.rawValue
    var rawText: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// 軟刪除：非 nil 代表在回收桶。
    var deletedAt: Date?

    var category: LedgerCategory?
    /// 付款帳戶；轉帳時為轉出帳戶。
    var account: LedgerAccount?
    /// 轉帳的轉入帳戶。
    var toAccount: LedgerAccount?
    var tags: [LedgerTag]? = []

    init(kind: TransactionKind, amount: Int, dayKey: Int, itemName: String) {
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.dayKey = dayKey
        self.itemName = itemName
    }

    var kind: TransactionKind {
        get { TransactionKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var source: TransactionSource {
        TransactionSource(rawValue: sourceRaw) ?? .manual
    }

    var day: DayKey { DayKey(rawValue: dayKey) }

    var tagList: [LedgerTag] { tags ?? [] }

    var isInTrash: Bool { deletedAt != nil }

    var displayName: String {
        if !itemName.isEmpty { return itemName }
        if kind == .transfer { return String(localized: "轉帳", bundle: .l10n) }
        return category?.name ?? String(localized: "未命名", bundle: .l10n)
    }

    /// 對收支的影響：收入為正、支出為負、轉帳為 0。
    var signedAmount: Int {
        switch kind {
        case .income: return amount
        case .expense: return -amount
        case .transfer: return 0
        }
    }

    /// 搜尋比對用（品項、分類、標籤、備註、商家、金額）。
    var searchBlob: String {
        let parts = [itemName, merchant, memo, category?.name ?? "", account?.name ?? "", String(amount)]
            + tagList.map(\.name)
        return TextNormalizer.searchKey(parts.joined(separator: " "))
    }
}
