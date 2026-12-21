import Foundation
import SwiftData

enum CategoryType: String, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .expense: String(localized: "支出", bundle: .l10n)
        case .income: String(localized: "收入", bundle: .l10n)
        }
    }
}

@Model
final class LedgerCategory {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = CategoryType.expense.rawValue
    var icon: String = "📦"
    var colorHex: String = "#64748B"
    var sortOrder: Int = 0
    /// 封存：不出現在選單，歷史紀錄保留。
    var archived: Bool = false

    @Relationship(deleteRule: .nullify, inverse: \LedgerTransaction.category)
    var transactions: [LedgerTransaction]? = []

    init(name: String, type: CategoryType, icon: String, colorHex: String, sortOrder: Int) {
        self.name = name
        self.typeRaw = type.rawValue
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
    }

    var type: CategoryType {
        get { CategoryType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var label: String { "\(icon) \(name)" }
}

@Model
final class LedgerTag {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "#3B82F6"

    @Relationship(deleteRule: .nullify, inverse: \LedgerTransaction.tags)
    var transactions: [LedgerTransaction]? = []

    init(name: String) {
        self.name = name
    }
}

/// 預算。`categoryID` 為 nil 代表每月總預算。
/// 用 ID 而不是關聯，是因為 CloudKit 要求關聯必須雙向，這裡不需要。
@Model
final class LedgerBudget {
    var id: UUID = UUID()
    var categoryID: UUID?
    var amount: Int = 0

    init(categoryID: UUID?, amount: Int) {
        self.categoryID = categoryID
        self.amount = amount
    }
}

/// 解析學習偏好：使用者在確認卡改過分類，下次同品名優先套用。
@Model
final class ParseRule {
    var id: UUID = UUID()
    var keyword: String = ""
    var categoryID: UUID?
    var hitCount: Int = 0
    var updatedAt: Date = Date()

    init(keyword: String, categoryID: UUID?) {
        self.keyword = keyword
        self.categoryID = categoryID
    }
}
