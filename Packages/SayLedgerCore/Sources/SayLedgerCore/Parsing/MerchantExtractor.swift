import Foundation

/// 抽出商家並正規化（seven／小七／711 → 7-ELEVEN）。
struct MerchantExtractor {
    let customAliases: [String: String]

    func extract(from text: String) -> (merchant: String?, rest: String) {
        if let hit = findAlias(in: text) {
            return (hit.canonical, RegexHelper.removing(hit.range, from: text))
        }
        let verbs = "買了|買|點了|點|吃了|吃|喝了|喝|消費|加油"
        if let match = RegexHelper.firstMatch("在(.{1,15}?)(?:\(verbs))", in: text),
           let name = match.group(1)?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            return (name, RegexHelper.removing(match.range, from: text))
        }
        return (nil, text)
    }

    private func findAlias(in text: String) -> (canonical: String, range: Range<String.Index>)? {
        var candidates: [(canonical: String, alias: String)] = []
        for (canonical, aliases) in BuiltinVocabulary.merchantAliases {
            candidates += aliases.map { (canonical: canonical, alias: $0) }
        }
        candidates += customAliases.map { (canonical: $0.value, alias: $0.key) }
        // 長的別名優先，避免「全家便利商店」被「全家」搶先
        candidates.sort { $0.alias.count > $1.alias.count }

        for candidate in candidates {
            guard let range = text.range(of: candidate.alias, options: .caseInsensitive) else { continue }
            if candidate.alias.contains(where: \.isNumber), touchesDigit(range, in: text) { continue }
            return (candidate.canonical, range)
        }
        return nil
    }

    /// 含數字的別名（711）不可是更長數字的一部分（例如金額 1711）。
    private func touchesDigit(_ range: Range<String.Index>, in text: String) -> Bool {
        let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
        let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
        return before.isASCIIDigit || after.isASCIIDigit
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
