import Foundation
import SayLedgerCore

/// 明細篩選條件。
struct RecordFilter: Equatable {
    enum Period: String, CaseIterable, Identifiable {
        case thisMonth
        case lastMonth
        case lastThreeMonths
        case thisYear
        case all

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .thisMonth: String(localized: "本月", bundle: .l10n)
            case .lastMonth: String(localized: "上月", bundle: .l10n)
            case .lastThreeMonths: String(localized: "近三個月", bundle: .l10n)
            case .thisYear: String(localized: "今年", bundle: .l10n)
            case .all: String(localized: "全部", bundle: .l10n)
            }
        }
    }

    var period: Period = .thisMonth
    var kinds: Set<TransactionKind> = []
    var categoryIDs: Set<UUID> = []
    var accountIDs: Set<UUID> = []
    var minAmount: Int?
    var maxAmount: Int?

    /// nil 代表不限日期。
    func dayRange(startDay: Int, today: DayKey) -> ClosedRange<DayKey>? {
        let current = PeriodCalculator.month(containing: today, startDay: startDay)
        switch period {
        case .thisMonth:
            return PeriodCalculator.range(for: current, startDay: startDay)
        case .lastMonth:
            return PeriodCalculator.range(for: current.adding(months: -1), startDay: startDay)
        case .lastThreeMonths:
            let start = PeriodCalculator.range(for: current.adding(months: -2), startDay: startDay).lowerBound
            return start...PeriodCalculator.range(for: current, startDay: startDay).upperBound
        case .thisYear:
            return DayKey(year: today.year, month: 1, day: 1)...DayKey(year: today.year, month: 12, day: 31)
        case .all:
            return nil
        }
    }

    var activeConditionCount: Int {
        [!kinds.isEmpty, !categoryIDs.isEmpty, !accountIDs.isEmpty, minAmount != nil || maxAmount != nil]
            .filter { $0 }
            .count
    }

    func matches(_ transaction: LedgerTransaction, searchKey: String) -> Bool {
        if !kinds.isEmpty, !kinds.contains(transaction.kind) { return false }
        if !categoryIDs.isEmpty {
            guard let id = transaction.category?.id, categoryIDs.contains(id) else { return false }
        }
        if !accountIDs.isEmpty {
            let ids = [transaction.account?.id, transaction.toAccount?.id].compactMap { $0 }
            guard ids.contains(where: { accountIDs.contains($0) }) else { return false }
        }
        if let minAmount, transaction.amount < minAmount { return false }
        if let maxAmount, transaction.amount > maxAmount { return false }
        if !searchKey.isEmpty, !transaction.searchBlob.contains(searchKey) { return false }
        return true
    }
}
