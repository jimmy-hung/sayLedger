import Foundation

/// 帳務月份。配合「每月起始日」，例如起始日 25 時，`2026-12` 代表 12/25～1/24。
public struct LedgerMonth: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public func adding(months: Int) -> LedgerMonth {
        let index = year * 12 + (month - 1) + months
        return LedgerMonth(year: index / 12, month: index % 12 + 1)
    }

    public static func < (lhs: LedgerMonth, rhs: LedgerMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public var description: String {
        String(format: "%04d-%02d", year, month)
    }
}

public enum PeriodCalculator {
    /// 起始日限制在 1～28，避免 2 月沒有 30、31 日的問題。
    public static func clampStartDay(_ startDay: Int) -> Int {
        min(max(startDay, 1), 28)
    }

    /// 某一天屬於哪個帳務月份。
    public static func month(containing day: DayKey, startDay: Int) -> LedgerMonth {
        let start = clampStartDay(startDay)
        let base = LedgerMonth(year: day.year, month: day.month)
        return day.day >= start ? base : base.adding(months: -1)
    }

    /// 帳務月份的日期區間（含頭尾）。
    public static func range(for month: LedgerMonth, startDay: Int, calendar: Calendar = .current) -> ClosedRange<DayKey> {
        let start = clampStartDay(startDay)
        let first = DayKey(year: month.year, month: month.month, day: start)
        let next = month.adding(months: 1)
        let last = DayKey(year: next.year, month: next.month, day: start).adding(days: -1, calendar: calendar)
        return first...last
    }

    /// 區間內的天數。
    public static func dayCount(of range: ClosedRange<DayKey>, calendar: Calendar = .current) -> Int {
        let from = range.lowerBound.date(calendar: calendar)
        let to = range.upperBound.date(calendar: calendar)
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return days + 1
    }

    /// 從 `today` 到區間結束還剩幾天（含今天）；今天不在區間內則回傳 0。
    public static func remainingDays(in range: ClosedRange<DayKey>, today: DayKey, calendar: Calendar = .current) -> Int {
        guard range.contains(today) else { return 0 }
        return dayCount(of: today...range.upperBound, calendar: calendar)
    }
}

public enum Allocation {
    /// 把總額平均分給 `count` 個品項，餘數從第一項開始各加 1。
    /// 例：95 分 2 項 → [48, 47]。
    public static func split(total: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let base = total / count
        let remainder = total % count
        return (0..<count).map { base + ($0 < remainder ? 1 : 0) }
    }
}
