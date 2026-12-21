import Foundation
import SayLedgerCore

struct CategoryTotal: Identifiable {
    let id: String
    let name: String
    let icon: String
    let colorHex: String
    let amount: Int
    var categoryID: UUID?
}

struct DailyTotal: Identifiable {
    var id: Int { day.rawValue }
    let day: DayKey
    let date: Date
    let amount: Int
}

struct MonthlyTotal: Identifiable {
    var id: String { month.description }
    let month: LedgerMonth
    let income: Int
    let expense: Int
}

/// 統計計算（純函式，方便日後補測試）。轉帳一律不計入收支。
enum LedgerAnalytics {
    static func totals(_ transactions: [LedgerTransaction], in range: ClosedRange<DayKey>? = nil) -> (income: Int, expense: Int) {
        var income = 0
        var expense = 0
        for transaction in transactions where range?.contains(transaction.day) ?? true {
            switch transaction.kind {
            case .income: income += transaction.amount
            case .expense: expense += transaction.amount
            case .transfer: break
            }
        }
        return (income, expense)
    }

    static func byCategory(_ transactions: [LedgerTransaction], kind: TransactionKind, in range: ClosedRange<DayKey>) -> [CategoryTotal] {
        var buckets: [String: CategoryTotal] = [:]
        for transaction in transactions where transaction.kind == kind && range.contains(transaction.day) {
            let key = transaction.category?.id.uuidString ?? "none"
            let previous = buckets[key]?.amount ?? 0
            buckets[key] = CategoryTotal(
                id: key,
                name: transaction.category?.name ?? String(localized: "未分類", bundle: .l10n),
                icon: transaction.category?.icon ?? "❔",
                colorHex: transaction.category?.colorHex ?? "#94A3B8",
                amount: previous + transaction.amount,
                categoryID: transaction.category?.id
            )
        }
        return buckets.values.sorted { $0.amount > $1.amount }
    }

    /// 超過 `limit` 類時，其餘合併成「其他」。
    static func collapse(_ totals: [CategoryTotal], limit: Int = 7) -> [CategoryTotal] {
        guard totals.count > limit else { return totals }
        let head = Array(totals.prefix(limit - 1))
        let rest = totals.dropFirst(limit - 1).reduce(0) { $0 + $1.amount }
        let others = CategoryTotal(id: "others", name: String(localized: "其他", bundle: .l10n), icon: "⋯", colorHex: "#94A3B8", amount: rest)
        return head + [others]
    }

    static func daily(_ transactions: [LedgerTransaction], kind: TransactionKind, range: ClosedRange<DayKey>,
                      calendar: Calendar) -> [DailyTotal] {
        var sums: [Int: Int] = [:]
        for transaction in transactions where transaction.kind == kind && range.contains(transaction.day) {
            sums[transaction.dayKey, default: 0] += transaction.amount
        }
        var result: [DailyTotal] = []
        var day = range.lowerBound
        while day <= range.upperBound {
            result.append(DailyTotal(day: day, date: day.date(calendar: calendar), amount: sums[day.rawValue] ?? 0))
            day = day.adding(days: 1, calendar: calendar)
        }
        return result
    }

    static func monthly(_ transactions: [LedgerTransaction], months: [LedgerMonth], startDay: Int,
                        calendar: Calendar) -> [MonthlyTotal] {
        months.map { month in
            let range = PeriodCalculator.range(for: month, startDay: startDay, calendar: calendar)
            let sums = totals(transactions, in: range)
            return MonthlyTotal(month: month, income: sums.income, expense: sums.expense)
        }
    }
}
