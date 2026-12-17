import Foundation

/// 把去掉日期、付款方式、商家之後的句子拆成逐項品項。
///
/// 核心規則（對應驗收案例）：
/// - 「衛生紙69膠帶25」→ 品名與金額成對拆分
/// - 逗號／頓號逐段拆分；缺金額的品項保留、不合併不丟棄
/// - 「A和B花了95」→ 總額平均分配並標示 isAllocated
/// - 先講品名、後講價格（「熱壓吐司配咖啡…吐司59咖啡35」）→ 以包含關係配對
/// - 「兩杯分解茶56」→ 數量 2、金額 56
enum ItemExtractor {
    private struct Slot {
        var name: String
        var amount: Int?
        var quantity: Int
        var isAllocated: Bool
        var isDeclared: Bool
        var isMatched = false
    }

    private struct Entry {
        let name: String
        let amount: Int?
    }

    // MARK: - 中文金額轉換

    /// 把代表金額的中文數字轉成阿拉伯數字；量詞前的（兩杯）與店名（五十嵐）不轉。
    static func convertChineseAmounts(_ text: String) -> String {
        let chars = Array(text)
        var output = ""
        var index = 0
        while index < chars.count {
            guard ChineseNumber.allCharacters.contains(chars[index]) else {
                output.append(chars[index])
                index += 1
                continue
            }
            var end = index
            while end < chars.count, ChineseNumber.allCharacters.contains(chars[end]) { end += 1 }
            let run = String(chars[index..<end])
            let remaining = String(chars[index...])
            let isException = BuiltinVocabulary.numeralNameExceptions.contains { remaining.hasPrefix($0) }
            let hasUnit = run.contains { "十百千萬".contains($0) }
            let isBeforeMeasure = end < chars.count && BuiltinVocabulary.measureWords.contains(chars[end])
            let qualifies = !isException && !isBeforeMeasure && (isBoundary(chars, at: end) || (hasUnit && run.count >= 2))
            if qualifies, let value = ChineseNumber.parse(run), value > 0 {
                output += String(value)
            } else {
                output += run
            }
            index = end
        }
        output = RegexHelper.replacing("([0-9]+(?:\\.[0-9]+)?)萬", in: output) { scaled($0.group(1), by: 10_000) }
        output = RegexHelper.replacing("([0-9]+(?:\\.[0-9]+)?)千", in: output) { scaled($0.group(1), by: 1000) }
        return output
    }

    private static func scaled(_ text: String?, by factor: Double) -> String {
        guard let text, let value = Double(text) else { return text ?? "" }
        return String(Int((value * factor).rounded()))
    }

    private static func isBoundary(_ chars: [Character], at index: Int) -> Bool {
        guard index < chars.count else { return true }
        let char = chars[index]
        if BuiltinVocabulary.separators.contains(char) || char == " " || char == "元" || char == "圓" { return true }
        if char == "塊" {
            let next = index + 1
            return next >= chars.count || chars[next] == "錢" || BuiltinVocabulary.separators.contains(chars[next])
        }
        return false
    }

    // MARK: - 總額

    /// 「花了95」「總共130」→ 總額。
    static func extractTotal(from text: String) -> (total: Int?, rest: String) {
        let pattern = "(?:總共花了|一共花了|共花了|花了|總共|一共|合計|總計|共)([0-9]+)(?:塊錢|元|塊)?"
        guard let match = RegexHelper.firstMatch(pattern, in: text),
              let total = match.group(1).flatMap({ Int($0) }) else { return (nil, text) }
        return (total, RegexHelper.removing(match.range, from: text))
    }

    // MARK: - 品項

    static func extractItems(from text: String, total initialTotal: Int?) -> (items: [ParsedItem], memo: String) {
        var slots: [Slot] = []
        var amountOnly: [Int] = []
        var memos: [String] = []
        var total = initialTotal

        let clauses = text.split { BuiltinVocabulary.separators.contains($0) }.map(String.init)
        for rawClause in clauses {
            let clause = stripFillers(rawClause)
            guard !clause.isEmpty else { continue }
            for entry in tokenize(clause) {
                let name = stripFillers(entry.name)
                if let amount = entry.amount {
                    if name.isEmpty {
                        amountOnly.append(amount)
                    } else {
                        addPriced(name: name, amount: amount, to: &slots)
                    }
                } else if !name.isEmpty, !BuiltinVocabulary.junkFragments.contains(name) {
                    if isCommentary(name) {
                        memos.append(name)
                    } else {
                        for part in splitCombo(name) {
                            let cleaned = cleanName(part)
                            slots.append(Slot(name: cleaned.name, amount: nil, quantity: cleaned.quantity,
                                              isAllocated: false, isDeclared: true))
                        }
                    }
                }
            }
        }

        // 只講金額的片段：數量剛好對上就依序配對；只有一個就當作總額
        var unmatched = slots.indices.filter { slots[$0].amount == nil }
        if !amountOnly.isEmpty {
            if !unmatched.isEmpty, amountOnly.count == unmatched.count {
                for (slotIndex, amount) in zip(unmatched, amountOnly) { slots[slotIndex].amount = amount }
                unmatched = []
            } else if !unmatched.isEmpty, total == nil, amountOnly.count == 1 {
                total = amountOnly[0]
            } else if slots.isEmpty {
                slots.append(Slot(name: "", amount: amountOnly[0], quantity: 1, isAllocated: false, isDeclared: false))
            }
        }

        // 有總額：扣掉已知金額後，把餘額分配給缺金額的品項
        if let total {
            if !unmatched.isEmpty {
                let known = slots.compactMap(\.amount).reduce(0, +)
                let remainder = total - known
                if remainder > 0 {
                    for (slotIndex, amount) in zip(unmatched, Allocation.split(total: remainder, count: unmatched.count)) {
                        slots[slotIndex].amount = amount
                        slots[slotIndex].isAllocated = true
                    }
                }
            } else if slots.isEmpty {
                slots.append(Slot(name: "", amount: total, quantity: 1, isAllocated: false, isDeclared: false))
            }
        }

        let items = slots.map {
            ParsedItem(name: $0.name, amount: $0.amount, quantity: $0.quantity, isAllocated: $0.isAllocated)
        }
        return (items, memos.joined(separator: "，"))
    }

    /// 有品名又有金額的片段：組合價拆分，或配對到先前宣告過的品名。
    private static func addPriced(name: String, amount: Int, to slots: inout [Slot]) {
        let parts = splitCombo(name)
        if parts.count > 1 {
            for (part, share) in zip(parts, Allocation.split(total: amount, count: parts.count)) {
                let cleaned = cleanName(part)
                slots.append(Slot(name: cleaned.name, amount: share, quantity: cleaned.quantity,
                                  isAllocated: true, isDeclared: false))
            }
            return
        }
        let cleaned = cleanName(name)
        if let index = slots.firstIndex(where: {
            $0.isDeclared && !$0.isMatched && !cleaned.name.isEmpty
                && ($0.name.contains(cleaned.name) || cleaned.name.contains($0.name))
        }) {
            slots[index].amount = amount
            slots[index].isMatched = true
        } else {
            slots.append(Slot(name: cleaned.name, amount: amount, quantity: cleaned.quantity,
                              isAllocated: false, isDeclared: false))
        }
    }

    /// 依數字切出（品名, 金額）；數字後接量詞的視為數量、併入品名。
    private static func tokenize(_ clause: String) -> [Entry] {
        var entries: [Entry] = []
        var buffer = ""
        var cursor = clause.startIndex
        for match in RegexHelper.allMatches("[0-9]+", in: clause) where match.range.lowerBound >= cursor {
            buffer += clause[cursor..<match.range.lowerBound]
            let digits = String(clause[match.range])
            cursor = match.range.upperBound
            if cursor < clause.endIndex, BuiltinVocabulary.measureWords.contains(clause[cursor]) {
                buffer += digits
                continue
            }
            entries.append(Entry(name: buffer, amount: Int(digits)))
            buffer = ""
            for suffix in BuiltinVocabulary.currencySuffixes where clause[cursor...].hasPrefix(suffix) {
                cursor = clause.index(cursor, offsetBy: suffix.count)
                break
            }
        }
        buffer += clause[cursor...]
        if !buffer.trimmingCharacters(in: .whitespaces).isEmpty {
            entries.append(Entry(name: buffer, amount: nil))
        }
        return entries
    }

    // MARK: - 字串清理

    static func stripFillers(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespaces)
        var changed = true
        while changed {
            changed = false
            for filler in BuiltinVocabulary.leadingFillers where result.hasPrefix(filler) && result.count > filler.count {
                result.removeFirst(filler.count)
                changed = true
            }
        }
        for suffix in BuiltinVocabulary.currencySuffixes where result.hasSuffix(suffix) {
            result.removeLast(suffix.count)
            break
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func isCommentary(_ text: String) -> Bool {
        BuiltinVocabulary.commentaryPrefixes.contains { text.hasPrefix($0) }
            || BuiltinVocabulary.commentaryWords.contains { text.contains($0) }
    }

    /// 「蘑菇鐵板麵和玉米蛋餅」→ 兩項。「加」「配」兩邊都要 ≥2 字才拆。
    static func splitCombo(_ name: String) -> [String] {
        var parts = [name]
        for conjunction in BuiltinVocabulary.conjunctions {
            parts = parts.flatMap { $0.components(separatedBy: conjunction) }
        }
        for strictConjunction in ["加", "配"] {
            parts = parts.flatMap { part -> [String] in
                guard let range = part.range(of: strictConjunction) else { return [part] }
                let left = String(part[..<range.lowerBound])
                let right = String(part[range.upperBound...])
                return left.count >= 2 && right.count >= 2 ? [left, right] : [part]
            }
        }
        return parts.map(stripFillers).filter { !$0.isEmpty }
    }

    /// 拆出數量、去贅字、去餐別前綴、去收入動詞。
    static func cleanName(_ raw: String) -> (name: String, quantity: Int) {
        let quantified = extractQuantity(raw)
        var name = stripFillers(quantified.name)
        for meal in BuiltinVocabulary.mealPrefixes where name.hasPrefix(meal) && name.count - meal.count >= 2 {
            name.removeFirst(meal.count)
            break
        }
        name = RegexHelper.replacing("^(?:發|領|收到|拿到)(?=薪|獎|年終|紅包|利息|股利)", in: name) { _ in "" }
        return (name, quantified.quantity)
    }

    private static func extractQuantity(_ text: String) -> (name: String, quantity: Int) {
        let measures = String(BuiltinVocabulary.measureWords)
        let number = "([0-9]+|[一二兩三四五六七八九十]+)"
        if let match = RegexHelper.firstMatch("^\(number)[\(measures)](.+)$", in: text),
           let rest = match.group(2) {
            return (rest, match.group(1).flatMap(ChineseNumber.number(from:)) ?? 1)
        }
        if let match = RegexHelper.firstMatch("^(.+?)\(number)[\(measures)]$", in: text),
           let rest = match.group(1) {
            return (rest, match.group(2).flatMap(ChineseNumber.number(from:)) ?? 1)
        }
        return (text, 1)
    }
}
