import Foundation

/// 以整數 `yyyyMMdd` 表示的「帳務日期」。
///
/// 為什麼不用 `Date`：記帳關心的是「哪一天」而不是「哪一刻」。
/// 存成整數可以避開時區換算（出國時日期不會跑掉），
/// 也讓 SwiftData `#Predicate` 用整數比較做區間查詢，快且可建索引。
public struct DayKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public init(year: Int, month: Int, day: Int) {
        self.rawValue = year * 10_000 + month * 100 + day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public var year: Int { rawValue / 10_000 }
    public var month: Int { (rawValue / 100) % 100 }
    public var day: Int { rawValue % 100 }

    /// 轉成當天中午的 `Date`（取中午可避免日光節約時間造成的跨日誤差）。
    public func date(calendar: Calendar = .current) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(days: Int, calendar: Calendar = .current) -> DayKey {
        let moved = calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar)
        return DayKey(moved, calendar: calendar)
    }

    /// 回傳合法日期；像 2 月 30 日這種不存在的日期會回傳 nil。
    public static func validated(year: Int, month: Int, day: Int, calendar: Calendar = .current) -> DayKey? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = calendar.date(from: parts) else { return nil }
        let key = DayKey(date, calendar: calendar)
        return key.month == month && key.day == day ? key : nil
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}
