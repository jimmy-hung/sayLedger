import Foundation

/// 從句子中抽出日期並移除該片段。未提日期時回傳今天。
struct DateExtractor {
    let today: DayKey
    let calendar: Calendar

    private static let relativeWords: [(String, Int)] = [
        ("大前天", -3), ("前天", -2), ("昨天", -1), ("昨日", -1), ("今天", 0), ("今日", 0)
    ]
    private static let weekdayIndex: [String: Int] = [
        "一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6, "天": 6
    ]
    private static let numberPattern = "[0-9一二三四五六七八九十]{1,3}"

    func extract(from text: String) -> (day: DayKey, rest: String) {
        if let result = extractRelative(text) ?? extractWeekday(text) ?? extractMonthDay(text)
            ?? extractSlashDate(text) ?? extractDayOfMonth(text) {
            return result
        }
        return (today, text)
    }

    private func extractRelative(_ text: String) -> (DayKey, String)? {
        for (word, offset) in Self.relativeWords {
            if let range = text.range(of: word) {
                return (today.adding(days: offset, calendar: calendar), RegexHelper.removing(range, from: text))
            }
        }
        return nil
    }

    /// 上週五、這禮拜三、星期一（未加前綴時取最近的過去那天）。
    private func extractWeekday(_ text: String) -> (DayKey, String)? {
        guard let match = RegexHelper.firstMatch("(上|這|本)?(?:週|周|禮拜|星期)([一二三四五六日天])", in: text),
              let dayText = match.group(2), let index = Self.weekdayIndex[dayText] else { return nil }
        let weekday = calendar.component(.weekday, from: today.date(calendar: calendar))
        let mondayOffset = (weekday + 5) % 7
        var target = today.adding(days: index - mondayOffset, calendar: calendar)
        let prefix = match.group(1)
        if prefix == "上" {
            target = target.adding(days: -7, calendar: calendar)
        } else if prefix == nil, target > today {
            target = target.adding(days: -7, calendar: calendar)
        }
        return (target, RegexHelper.removing(match.range, from: text))
    }

    /// 12月16日、十二月三號、2026年1月5日。
    private func extractMonthDay(_ text: String) -> (DayKey, String)? {
        let pattern = "(?:([0-9]{4})年)?(\(Self.numberPattern))月(\(Self.numberPattern))[日號]"
        guard let match = RegexHelper.firstMatch(pattern, in: text),
              let month = match.group(2).flatMap(ChineseNumber.number(from:)),
              let day = match.group(3).flatMap(ChineseNumber.number(from:)) else { return nil }
        let year = match.group(1).flatMap { Int($0) }
        guard let key = resolve(year: year, month: month, day: day) else { return nil }
        return (key, RegexHelper.removing(match.range, from: text))
    }

    /// 12/3。
    private func extractSlashDate(_ text: String) -> (DayKey, String)? {
        guard let match = RegexHelper.firstMatch("(?<![0-9])([0-9]{1,2})/([0-9]{1,2})(?![0-9])", in: text),
              let month = match.group(1).flatMap({ Int($0) }),
              let day = match.group(2).flatMap({ Int($0) }),
              let key = resolve(year: nil, month: month, day: day) else { return nil }
        return (key, RegexHelper.removing(match.range, from: text))
    }

    /// 這個月 5 號、5號（若在未來則視為上個月）。
    private func extractDayOfMonth(_ text: String) -> (DayKey, String)? {
        guard let match = RegexHelper.firstMatch("(?:這個月|本月)?(\(Self.numberPattern))號", in: text),
              let day = match.group(1).flatMap(ChineseNumber.number(from:)) else { return nil }
        let current = DayKey.validated(year: today.year, month: today.month, day: day, calendar: calendar)
        let key: DayKey?
        if let current, current <= today {
            key = current
        } else {
            let previous = LedgerMonth(year: today.year, month: today.month).adding(months: -1)
            key = DayKey.validated(year: previous.year, month: previous.month, day: day, calendar: calendar)
        }
        guard let key else { return nil }
        return (key, RegexHelper.removing(match.range, from: text))
    }

    /// 沒講年份時，若日期在未來就視為去年。
    private func resolve(year: Int?, month: Int, day: Int) -> DayKey? {
        guard let key = DayKey.validated(year: year ?? today.year, month: month, day: day, calendar: calendar) else {
            return nil
        }
        if year == nil, key > today {
            return DayKey.validated(year: today.year - 1, month: month, day: day, calendar: calendar)
        }
        return key
    }
}
