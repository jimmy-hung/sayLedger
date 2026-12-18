import Foundation
import SwiftData

/// 第一次開啟時建立預設分類與帳戶。
enum DataSeeder {
    static let expenseDefaults: [(String, String, String)] = [
        ("飲食", "🍜", "#F97316"), ("交通", "🚇", "#0EA5E9"), ("購物", "🛍️", "#EC4899"),
        ("日用品", "🧻", "#14B8A6"), ("居住", "🏠", "#8B5CF6"), ("娛樂", "🎮", "#F59E0B"),
        ("醫療", "💊", "#E5484D"), ("教育", "📚", "#3B82F6"), ("人際", "🎁", "#D946EF"),
        ("家庭", "👨‍👩‍👧", "#22C55E"), ("訂閱", "🔁", "#6366F1"), ("其他", "📦", "#64748B")
    ]

    static let incomeDefaults: [(String, String, String)] = [
        ("薪資", "💰", "#16A34A"), ("獎金", "🎉", "#22C55E"), ("投資", "📈", "#0EA5E9"),
        ("兼職", "💼", "#14B8A6"), ("退款", "↩️", "#64748B"), ("其他收入", "➕", "#94A3B8")
    ]

    static func seedIfNeeded(_ context: ModelContext) {
        let categoryCount = (try? context.fetchCount(FetchDescriptor<LedgerCategory>())) ?? 0
        if categoryCount == 0 {
            for (index, item) in expenseDefaults.enumerated() {
                context.insert(LedgerCategory(name: item.0, type: .expense, icon: item.1, colorHex: item.2, sortOrder: index))
            }
            for (index, item) in incomeDefaults.enumerated() {
                context.insert(LedgerCategory(name: item.0, type: .income, icon: item.1, colorHex: item.2, sortOrder: index))
            }
        }

        let accountCount = (try? context.fetchCount(FetchDescriptor<LedgerAccount>())) ?? 0
        if accountCount == 0 {
            context.insert(LedgerAccount(name: "現金", kind: .cash, colorHex: "#16A34A", sortOrder: 0))
            context.insert(LedgerAccount(name: "銀行帳戶", kind: .bank, colorHex: "#3B82F6", sortOrder: 1))
            context.insert(LedgerAccount(name: "悠遊卡", kind: .other, colorHex: "#0EA5E9", sortOrder: 2))
        }
        try? context.save()
    }
}
