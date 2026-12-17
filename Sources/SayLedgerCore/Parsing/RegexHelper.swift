import Foundation

/// NSRegularExpression 的薄包裝（ICU 語法，支援 lookbehind）。
struct RegexMatch {
    let range: Range<String.Index>
    let groups: [String?]

    func group(_ index: Int) -> String? {
        index < groups.count ? groups[index] : nil
    }
}

enum RegexHelper {
    static func firstMatch(_ pattern: String, in text: String, caseInsensitive: Bool = false) -> RegexMatch? {
        guard let regex = makeRegex(pattern, caseInsensitive: caseInsensitive) else { return nil }
        let whole = NSRange(text.startIndex..., in: text)
        guard let result = regex.firstMatch(in: text, range: whole) else { return nil }
        return makeMatch(result, in: text)
    }

    static func allMatches(_ pattern: String, in text: String) -> [RegexMatch] {
        guard let regex = makeRegex(pattern, caseInsensitive: false) else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: whole).compactMap { makeMatch($0, in: text) }
    }

    static func replacing(_ pattern: String, in text: String, using transform: (RegexMatch) -> String) -> String {
        let matches = allMatches(pattern, in: text)
        guard !matches.isEmpty else { return text }
        var output = ""
        var cursor = text.startIndex
        for match in matches {
            output += text[cursor..<match.range.lowerBound]
            output += transform(match)
            cursor = match.range.upperBound
        }
        output += text[cursor...]
        return output
    }

    static func removing(_ range: Range<String.Index>, from text: String) -> String {
        String(text[..<range.lowerBound]) + String(text[range.upperBound...])
    }

    private static func makeRegex(_ pattern: String, caseInsensitive: Bool) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private static func makeMatch(_ result: NSTextCheckingResult, in text: String) -> RegexMatch? {
        guard let range = Range(result.range, in: text) else { return nil }
        let groups: [String?] = (0..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: text).map { String(text[$0]) }
        }
        return RegexMatch(range: range, groups: groups)
    }
}
