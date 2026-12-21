import Foundation
import SayLedgerCore
import SwiftData

/// 第一次開啟時建立預設分類與帳戶，名稱用當下的 App 語言。
/// 之後切換語言不會改名（使用者可能已經自己改過名稱）；解析器透過 `DefaultNames` 認得各語言的名稱。
enum DataSeeder {
    /// 分類代號 → 圖示、顏色（順序就是預設排序）。
    static let expenseStyles: [String: (String, String)] = [
        "飲食": ("🍜", "#F97316"), "交通": ("🚇", "#0EA5E9"), "購物": ("🛍️", "#EC4899"),
        "日用品": ("🧻", "#14B8A6"), "居住": ("🏠", "#8B5CF6"), "娛樂": ("🎮", "#F59E0B"),
        "醫療": ("💊", "#E5484D"), "教育": ("📚", "#3B82F6"), "人際": ("🎁", "#D946EF"),
        "家庭": ("👨‍👩‍👧", "#22C55E"), "訂閱": ("🔁", "#6366F1"), "其他": ("📦", "#64748B")
    ]

    static let incomeStyles: [String: (String, String)] = [
        "薪資": ("💰", "#16A34A"), "獎金": ("🎉", "#22C55E"), "投資": ("📈", "#0EA5E9"),
        "兼職": ("💼", "#14B8A6"), "退款": ("↩️", "#64748B"), "其他收入": ("➕", "#94A3B8")
    ]

    static func seedIfNeeded(_ context: ModelContext, language: AppLanguage = L10n.language) {
        let code = language.rawValue
        let categoryCount = (try? context.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
        if categoryCount == 0 {
            for (index, canonical) in DefaultNames.expenseCategories.enumerated() {
                let style = expenseStyles[canonical] ?? ("📦", "#64748B")
                context.insert(LedgerCategory(name: DefaultNames.name(canonical, language: code), type: .expense,
                                              icon: style.0, colorHex: style.1, sortOrder: index))
            }
            for (index, canonical) in DefaultNames.incomeCategories.enumerated() {
                let style = incomeStyles[canonical] ?? ("➕", "#94A3B8")
                context.insert(LedgerCategory(name: DefaultNames.name(canonical, language: code), type: .income,
                                              icon: style.0, colorHex: style.1, sortOrder: index))
            }
        }

        let accountCount = (try? context.fetchCount(FetchDescriptor<LedgerAccount>())) ?? 0
        if accountCount == 0 {
            let colors = ["#16A34A", "#3B82F6", "#0EA5E9"]
            for (index, canonical) in DefaultNames.defaultAccounts(language: code).enumerated() {
                let kind: AccountKind = switch canonical {
                case DefaultNames.cash: .cash
                case DefaultNames.bankAccount: .bank
                default: .other
                }
                context.insert(LedgerAccount(name: DefaultNames.name(canonical, language: code), kind: kind,
                                             colorHex: colors[index % colors.count], sortOrder: index))
            }
        }
        try? context.save()
    }
}
