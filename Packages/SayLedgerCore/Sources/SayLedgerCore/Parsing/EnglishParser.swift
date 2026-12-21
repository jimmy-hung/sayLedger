import Foundation

/// 英文規則解析：「Coffee 45 and a bagel 30 at Starbucks with cash」→ 確認卡草稿。
///
/// 輸出和中文解析器相同的 `ParseDraft`，App 端完全共用確認卡、組合選擇、分段流程。
/// 處理順序：正規化 → 日期 → 轉帳 → 依地點切段 →（每段）付款方式 → 商家 → 總額 → 品項 → 分類。
/// 內部一律用小寫比對；品名首字大寫、未知商家每個字首大寫後輸出。
enum EnglishParser {
    static func parseSegments(_ input: String, context: ParseContext) -> [ParseDraft] {
        var warnings: [ParseWarning] = []
        var text = input
        if text.count > RuleParser.maxLength {
            text = String(text.prefix(RuleParser.maxLength))
            warnings.append(.truncatedText)
        }
        text = normalize(text)
        let dated = EnglishDateExtractor(today: context.today, calendar: context.calendar).extract(from: text)
        text = dated.rest

        let payments = EnglishPaymentExtractor(accountNames: context.accountNames)
        if let transfer = parseTransfer(text, payments: payments, day: dated.day, rawText: input) {
            return [transfer]
        }

        let pieces = split(text, customAliases: context.merchantAliases)
        var drafts = pieces.enumerated().map { index, piece in
            parseBody(piece, day: dated.day, warnings: index == 0 ? warnings : [], rawText: input, context: context)
        }
        // 只有最後一段講付款方式：整句共用（同中文規則）
        if drafts.count > 1, let last = drafts.last, last.paymentName != nil,
           drafts.dropLast().allSatisfy({ $0.paymentName == nil }) {
            for index in drafts.indices {
                drafts[index].paymentName = last.paymentName
                drafts[index].isNewPayment = last.isNewPayment
            }
        }
        return drafts
    }

    // MARK: - 正規化

    /// 小寫、統一引號與空白、去掉貨幣符號、千分位、小數四捨五入。
    static func normalize(_ input: String) -> String {
        var text = input.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{FF04}", with: "$")
        // 全形數字與標點轉半形
        text = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        // 千分位：1,200 → 1200（逗號後剛好三位數且不是列舉）
        text = RegexHelper.replacing("(?<=[0-9]),(?=[0-9]{3}(?![0-9]))", in: text) { _ in "" }
        // 貨幣：$45、nt$45、usd 45、45 dollars、45 bucks、45 ntd
        text = RegexHelper.replacing("(?:nt\\$|us\\$|rm|\\$|(?:ntd|twd|usd|php|idr|thb|myr)\\s*)(?=[0-9])", in: text) { _ in "" }
        text = RegexHelper.replacing("(?<=[0-9])\\s*(?:dollars?|bucks?|ntd|twd|usd|nt|pesos?|baht|ringgit|rupiah)\\b", in: text) { _ in "" }
        // 小數：4.50 → 5（金額只存整數）
        text = RegexHelper.replacing("[0-9]+\\.[0-9]+", in: text) { match in
            let value = Double(text[match.range]) ?? 0
            return String(Int(value.rounded()))
        }
        text = RegexHelper.replacing("\\s+", in: text) { _ in " " }
        return text.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - 轉帳

    /// 「transfer 5000 from bank to cash」「moved 300 from cash to easycard」。
    private static func parseTransfer(
        _ text: String, payments: EnglishPaymentExtractor, day: DayKey, rawText: String
    ) -> ParseDraft? {
        let verb = "(?:i\\s+)?(?:transfer(?:red)?|move[d]?|withdr[ae]w|deposit(?:ed)?)"
        let amountFirst = "^\(verb)\\s+([0-9]+)\\s+from\\s+(?:my\\s+)?(.+?)\\s+(?:to|into)\\s+(?:my\\s+)?(.+)$"
        let amountLast = "^\(verb)\\s+from\\s+(?:my\\s+)?(.+?)\\s+(?:to|into)\\s+(?:my\\s+)?(.+?)\\s+([0-9]+)$"
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ",.; "))
        var parts: (amount: String, from: String, to: String)?
        if let match = RegexHelper.firstMatch(amountFirst, in: trimmed),
           let amount = match.group(1), let from = match.group(2), let destination = match.group(3) {
            parts = (amount, from, destination)
        } else if let match = RegexHelper.firstMatch(amountLast, in: trimmed),
                  let from = match.group(1), let destination = match.group(2), let amount = match.group(3) {
            parts = (amount, from, destination)
        }
        guard let parts, let amount = Int(parts.amount) else { return nil }
        let from = payments.resolve(parts.from)
        let destination = payments.resolve(parts.to)
        return ParseDraft(
            kind: .transfer, day: day, merchant: nil,
            paymentName: from.name, isNewPayment: from.isNew,
            transferToName: destination.name, isNewTransferTo: destination.isNew,
            items: [ParsedItem(name: "Transfer", amount: amount)],
            memo: "", tagNames: [], rawText: rawText, warnings: []
        )
    }

    // MARK: - 依地點切段

    /// 「…, then went to Starbucks and got…」「… and then at FamilyMart …」→ 切成多段。
    /// 切出來的段落抓不到商家時併回前一段。
    static func split(_ text: String, customAliases: [String: String]) -> [String] {
        let marker = "\u{1F}"
        let boundary = "\\s*,?\\s*(?:and\\s+)?(?:then|after that|afterwards|later|also)\\s*,?\\s+(?:i\\s+|we\\s+)?"
            + "(?:went\\s+to|go\\s+to|stopped\\s+(?:by|at)|headed\\s+to|at)\\s+"
        var marked = RegexHelper.replacing(boundary, in: text) { _ in "\(marker)at " }
        marked = RegexHelper.replacing("\\s*[,;]\\s*(?=at\\s)", in: marked) { _ in marker }
        let pieces = marked.components(separatedBy: marker)
        guard pieces.count >= 2 else { return [text] }
        let merchants = EnglishMerchantExtractor(customAliases: customAliases)
        var segments: [String] = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: CharacterSet(charactersIn: ",.; "))
            guard !trimmed.isEmpty else { continue }
            if segments.isEmpty || merchants.extract(from: trimmed).merchant != nil {
                segments.append(trimmed)
            } else {
                segments[segments.count - 1] += ", " + trimmed
            }
        }
        return segments.isEmpty ? [text] : segments
    }

    // MARK: - 單段

    private static func parseBody(
        _ text: String, day: DayKey, warnings initialWarnings: [ParseWarning], rawText: String, context: ParseContext
    ) -> ParseDraft {
        var warnings = initialWarnings
        let payment = EnglishPaymentExtractor(accountNames: context.accountNames).extract(from: text)
        let merchant = EnglishMerchantExtractor(customAliases: context.merchantAliases).extract(from: payment.rest)
        let total = EnglishItemExtractor.extractTotal(from: merchant.rest)
        let kind: TransactionKind = EnglishVocabulary.isIncome(rawText.lowercased()) ? .income : .expense
        var extraction = EnglishItemExtractor.extractItems(from: total.rest, total: total.total)

        if extraction.items.count > RuleParser.maxItems {
            extraction.items = Array(extraction.items.prefix(RuleParser.maxItems))
            warnings.append(.tooManyItems)
        }
        if extraction.items.isEmpty { warnings.append(.nothingFound) }
        if let known = extraction.mismatchKnownAmount, let sharedTotal = extraction.sharedTotal {
            warnings.append(.totalTooSmall(total: sharedTotal, knownAmount: known))
        }
        let sharedTotal = extraction.items.count >= 2 ? extraction.sharedTotal : nil

        let classifier = CategoryClassifier(
            expenseCategories: context.expenseCategories,
            incomeCategories: context.incomeCategories,
            learned: context.learnedCategories
        )
        let items = extraction.items.map { item in
            var classified = item
            classified.categoryName = classifier.classify(itemName: item.name, merchant: merchant.merchant, kind: kind)
            return classified
        }
        let tags = Array(context.tagNames.filter { !$0.isEmpty && rawText.localizedCaseInsensitiveContains($0) }.prefix(3))
        return ParseDraft(
            kind: kind, day: day, merchant: merchant.merchant,
            paymentName: payment.name, isNewPayment: payment.isNew,
            transferToName: nil, isNewTransferTo: false,
            items: items, memo: "", tagNames: tags, rawText: rawText, warnings: warnings,
            sharedTotal: sharedTotal,
            sharedTotalCoversAll: sharedTotal != nil && extraction.sharedTotalCoversAll
        )
    }

    /// 首字大寫（品名）。
    static func capitalizedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

// MARK: - 日期

struct EnglishDateExtractor {
    let today: DayKey
    let calendar: Calendar

    private static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let months = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"
    ]

    func extract(from text: String) -> (day: DayKey, rest: String) {
        // 時段只移除、不影響日期
        let cleaned = RegexHelper.replacing(
            "\\b(?:this\\s+(?:morning|afternoon|evening)|tonight|last\\s+night|for\\s+(?:breakfast|brunch|lunch|dinner))\\b",
            in: text
        ) { match in
            // 「last night」代表昨天，留給下面判斷
            text[match.range] == "last night" ? "yesterday" : ""
        }
        if let result = relative(cleaned) ?? weekday(cleaned) ?? monthDay(cleaned) ?? slash(cleaned) {
            return (result.0, tidy(result.1))
        }
        return (today, tidy(cleaned))
    }

    private func tidy(_ text: String) -> String {
        RegexHelper.replacing("\\s+", in: text) { _ in " " }.trimmingCharacters(in: CharacterSet(charactersIn: ",. "))
    }

    private func relative(_ text: String) -> (DayKey, String)? {
        let words: [(String, Int)] = [("the day before yesterday", -2), ("yesterday", -1), ("today", 0)]
        for (word, offset) in words {
            if let match = RegexHelper.firstMatch("\\b(?:on\\s+)?\(word)\\b", in: text) {
                return (today.adding(days: offset, calendar: calendar), RegexHelper.removing(match.range, from: text))
            }
        }
        return nil
    }

    /// last friday、this monday、on tuesday（沒前綴時取最近的過去那天）。
    private func weekday(_ text: String) -> (DayKey, String)? {
        let names = Self.weekdays.joined(separator: "|")
        guard let match = RegexHelper.firstMatch("\\b(?:(last|this|on)\\s+)?(\(names))\\b", in: text),
              let name = match.group(2), let index = Self.weekdays.firstIndex(of: name) else { return nil }
        let weekday = calendar.component(.weekday, from: today.date(calendar: calendar))
        let mondayOffset = (weekday + 5) % 7
        var target = today.adding(days: index - mondayOffset, calendar: calendar)
        let prefix = match.group(1)
        if prefix == "last" {
            target = target.adding(days: -7, calendar: calendar)
        } else if prefix != "this", target > today {
            target = target.adding(days: -7, calendar: calendar)
        }
        return (target, RegexHelper.removing(match.range, from: text))
    }

    /// dec 3、december 3rd、3 dec、on the 3rd of december。
    private func monthDay(_ text: String) -> (DayKey, String)? {
        let month = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?"
        let day = "([0-9]{1,2})(?:st|nd|rd|th)?"
        if let match = RegexHelper.firstMatch("\\b(?:on\\s+)?\(month)\\s+\(day)\\b", in: text),
           let monthText = match.group(1), let dayText = match.group(2),
           let key = resolve(month: monthText, day: dayText) {
            return (key, RegexHelper.removing(match.range, from: text))
        }
        if let match = RegexHelper.firstMatch("\\b(?:on\\s+)?(?:the\\s+)?\(day)\\s+(?:of\\s+)?\(month)\\b", in: text),
           let dayText = match.group(1), let monthText = match.group(2),
           let key = resolve(month: monthText, day: dayText) {
            return (key, RegexHelper.removing(match.range, from: text))
        }
        return nil
    }

    private func slash(_ text: String) -> (DayKey, String)? {
        guard let match = RegexHelper.firstMatch("\\b(?:on\\s+)?([0-9]{1,2})/([0-9]{1,2})\\b", in: text),
              let month = match.group(1).flatMap({ Int($0) }), let day = match.group(2).flatMap({ Int($0) }),
              let key = resolve(month: month, day: day) else { return nil }
        return (key, RegexHelper.removing(match.range, from: text))
    }

    private func resolve(month monthText: String, day dayText: String) -> DayKey? {
        guard let month = Self.months.firstIndex(of: String(monthText.prefix(3))), let day = Int(dayText) else { return nil }
        return resolve(month: month + 1, day: day)
    }

    /// 沒講年份：日期在未來就當作去年。
    private func resolve(month: Int, day: Int) -> DayKey? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var key = DayKey(year: today.year, month: month, day: day)
        if key > today { key = DayKey(year: today.year - 1, month: month, day: day) }
        return key
    }
}

// MARK: - 付款方式

struct EnglishPaymentExtractor {
    let accountNames: [String]

    struct Result {
        let name: String?
        let isNew: Bool
        let rest: String
    }

    func extract(from text: String) -> Result {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ",.; "))
        // 1. paid with / using / by / via / on + 付款方式（最多 4 個字、不含數字）
        let pattern = "(?:,\\s*)?\\b(?:(?:and\\s+)?(?:paid|deposited|put)\\s+(?:it\\s+)?"
            + "(?:with|using|by|via|in|on|into|to)|with|using|by|via|on|in|into)"
            + "\\s+(?:my\\s+|a\\s+|the\\s+)?([a-z][a-z'+&.\\- ]{0,30}?)$"
        if let match = RegexHelper.firstMatch(pattern, in: trimmed), let raw = match.group(1) {
            let words = raw.split(separator: " ")
            let known = EnglishVocabulary.paymentCanonical(for: raw) != nil
                || accountNames.contains { $0.caseInsensitiveCompare(raw) == .orderedSame }
            // 「with milk」「on sale」不是付款方式：未知名稱只在明講 paid with/using/via 時接受
            let explicit = trimmed[match.range].contains("paid") || trimmed[match.range].contains("using")
                || trimmed[match.range].contains("via")
            if known || (explicit && words.count <= 3) {
                let resolved = resolve(raw)
                return Result(name: resolved.name, isNew: resolved.isNew, rest: Self.tidy(String(trimmed[..<match.range.lowerBound])))
            }
        }
        // 2. 句尾直接講：「lunch 180 cash」「… paid cash」
        let tail = RegexHelper.firstMatch("(?:,\\s*)?(?:\\b(?:paid|pay|in)\\s+)?([a-z][a-z'+&.\\- ]{0,30})$", in: trimmed)
        if let tail, let raw = tail.group(1) {
            // 從最長的字尾開始找已知名稱
            let words = raw.split(separator: " ").map(String.init)
            for start in words.indices {
                let candidate = words[start...].joined(separator: " ")
                if EnglishVocabulary.paymentCanonical(for: candidate) != nil
                    || accountNames.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
                    let resolved = resolve(candidate)
                    var rest = String(trimmed.dropLast(candidate.count)).trimmingCharacters(in: .whitespaces)
                    rest = RegexHelper.replacing("(?:,|\\b(?:paid|pay|in|into|to|with|by|using|via|on))\\s*$", in: rest) { _ in "" }
                    return Result(name: resolved.name, isNew: resolved.isNew, rest: Self.tidy(rest))
                }
            }
        }
        return Result(name: nil, isNew: false, rest: trimmed)
    }

    private static func tidy(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: ",.; "))
    }

    /// 口語名稱 → 帳本裡的帳戶名稱；對不到時給英文的新名稱。
    func resolve(_ raw: String) -> (name: String, isNew: Bool) {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
        if let existing = accountNames.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return (existing, false)
        }
        if let canonical = EnglishVocabulary.paymentCanonical(for: trimmed) {
            if let existing = DefaultNames.existing(canonical.key, in: accountNames) { return (existing, false) }
            return (canonical.display, true)
        }
        return (trimmed.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " "), true)
    }
}

// MARK: - 商家

struct EnglishMerchantExtractor {
    let customAliases: [String: String]

    struct Result {
        let merchant: String?
        let rest: String
    }

    private static let stopWords = "bought|buy|got|get|had|have|ordered|order|grabbed|for|and|spent|paid|pay|with|using|by|via|then"

    func extract(from text: String) -> Result {
        // 1. 使用者自訂別名、已知品牌（取最早出現的；同位置取較長的）
        var best: (range: Range<String.Index>, name: String)?
        var candidates: [(alias: String, name: String, needsPreposition: Bool)] = customAliases.map {
            ($0.key.lowercased(), $0.value, false)
        }
        for (name, aliases) in EnglishVocabulary.merchantAliases {
            for alias in aliases { candidates.append((alias, name, EnglishVocabulary.ambiguousMerchants.contains(name))) }
        }
        for candidate in candidates where !candidate.alias.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: candidate.alias)
            let prefix = candidate.needsPreposition ? "\\b(?:at|from)\\s+(?:the\\s+)?" : "(?:\\b(?:at|from)\\s+(?:the\\s+)?)?"
            let suffix = candidate.needsPreposition ? "(?!\\s+(?:station|stop|line|ride|trip))" : ""
            guard let match = RegexHelper.firstMatch("\(prefix)(?<![a-z0-9])\(escaped)(?![a-z0-9])\(suffix)", in: text) else { continue }
            if let current = best {
                let earlier = match.range.lowerBound < current.range.lowerBound
                let sameStartLonger = match.range.lowerBound == current.range.lowerBound
                    && text.distance(from: match.range.lowerBound, to: match.range.upperBound)
                    > text.distance(from: current.range.lowerBound, to: current.range.upperBound)
                guard earlier || sameStartLonger else { continue }
            }
            best = (match.range, candidate.name)
        }
        if let best {
            return Result(merchant: best.name, rest: tidy(RegexHelper.removing(best.range, from: text)))
        }
        // 2. at / from + 店名（最多 4 個字，遇到動詞、數字、標點就停）
        let pattern = "\\b(?:at|from)\\s+(?:the\\s+)?([a-z][a-z0-9'&.\\-]*(?:\\s+(?!(?:\(Self.stopWords))\\b)[a-z][a-z0-9'&.\\-]*){0,3})"
            + "(?=\\s+(?:\(Self.stopWords))\\b|\\s*[,;.]|\\s+[0-9]|$)"
        if let match = RegexHelper.firstMatch(pattern, in: text), let raw = match.group(1) {
            let name = raw.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            return Result(merchant: name, rest: tidy(RegexHelper.removing(match.range, from: text)))
        }
        return Result(merchant: nil, rest: text)
    }

    private func tidy(_ text: String) -> String {
        RegexHelper.replacing("\\s+", in: text) { _ in " " }.trimmingCharacters(in: CharacterSet(charactersIn: ",. "))
    }
}

// MARK: - 品項

enum EnglishItemExtractor {
    struct TotalResult {
        let total: Int?
        let rest: String
    }

    struct Extraction {
        var items: [ParsedItem]
        var sharedTotal: Int?
        var sharedTotalCoversAll: Bool
        var mismatchKnownAmount: Int?
    }

    /// 句尾總額：「total 120」「120 in total」「for 95 altogether」「spent 300」。
    static func extractTotal(from input: String) -> TotalResult {
        let text = input.trimmingCharacters(in: CharacterSet(charactersIn: ",.; "))
        let patterns = [
            "(?:,\\s*)?\\b(?:(?:it\\s+)?(?:was|came\\s+to)\\s+)?(?:total(?:ly)?|altogether|all\\s+together|overall|in\\s+total)"
                + "\\s*(?:of|was|is|:|=)?\\s*([0-9]+)$",
            "(?:,\\s*)?(?:for\\s+)?([0-9]+)\\s+(?:in\\s+total|total|altogether|all\\s+together|overall)$",
            "(?:,\\s*)?\\b(?:(?:i\\s+)?spent|paid|cost)\\s+([0-9]+)$"
        ]
        for pattern in patterns {
            if let match = RegexHelper.firstMatch(pattern, in: text), let value = match.group(1).flatMap({ Int($0) }) {
                return TotalResult(total: value, rest: RegexHelper.removing(match.range, from: text))
            }
        }
        return TotalResult(total: nil, rest: text)
    }

    private struct Slot {
        var name: String
        var amount: Int?
        var quantity: Int
        var isAllocated = false
    }

    static func extractItems(from text: String, total: Int?) -> Extraction {
        // 「with friends」是同行者不是品項
        let cleaned = RegexHelper.replacing(
            "\\bwith\\s+(?:my\\s+)?(?:friends?|coworkers?|colleagues?|family|wife|husband|kids|parents"
                + "|boyfriend|girlfriend|mom|dad|team)\\b",
            in: text
        ) { _ in "" }
        let pieces = cleaned
            .components(separatedBy: CharacterSet(charactersIn: ",;"))
            .flatMap { $0.components(separatedBy: " and ") }
            .flatMap { $0.components(separatedBy: " plus ") }
            .flatMap { $0.components(separatedBy: " & ") }
        var slots: [Slot] = []
        for piece in pieces {
            if let slot = parsePiece(piece) { slots.append(slot) }
        }
        return allocate(slots, total: total)
    }

    /// 單一品項：「two lattes 90」「a bagel for 30」「coffee x2 90」「2 donuts 25 each」。
    private static func parsePiece(_ raw: String) -> Slot? {
        var words = raw.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        // 「each」：單價 × 數量
        var each = false
        if words.last == "each" || words.last == "apiece" {
            each = true
            words.removeLast()
        }
        // 金額取最後一個數字；後面接的「to the airport」「at the station」這類介系詞片語丟掉，其他併回品名
        var amount: Int?
        let numberIndices = words.indices.filter { Int(words[$0]) != nil }
        // 唯一的數字在最前面、後面還有品名（「2 donuts」）→ 那是數量，不是金額
        let onlyLeadingQuantity = numberIndices == [0] && words.count > 1
        if let index = numberIndices.last, !onlyLeadingQuantity {
            amount = Int(words[index])
            let after = Array(words[(index + 1)...])
            words = Array(words[..<index])
            if let first = after.first, !EnglishVocabulary.prepositions.contains(first) {
                words += after
            }
        }
        var quantity = 1
        words = stripFillers(words)
        if let first = words.first {
            if let value = EnglishVocabulary.quantityWords[first] ?? Int(first), words.count > 1 {
                quantity = value
                words.removeFirst()
            }
        }
        if let index = words.firstIndex(where: { RegexHelper.firstMatch("^(?:x[0-9]+|[0-9]+x)$", in: $0) != nil }) {
            quantity = Int(words[index].filter(\.isNumber)) ?? quantity
            words.remove(at: index)
        }
        words = stripFillers(words)
        // 剩下的獨立數字（「coffee 2 90」）當數量
        if let index = words.firstIndex(where: { Int($0) != nil }), words.count > 1 {
            quantity = Int(words[index]) ?? quantity
            words.remove(at: index)
        }
        while let last = words.last, EnglishVocabulary.trailingFillers.contains(last) { words.removeLast() }
        // 餐別在前：「lunch noodles」→「noodles」；只有餐別就保留（「lunch 180」）
        if words.count > 1, let first = words.first, EnglishVocabulary.meals.contains(first) { words.removeFirst() }
        let name = words.joined(separator: " ")
        if each, let unit = amount { amount = unit * quantity }
        guard !name.isEmpty || amount != nil else { return nil }
        return Slot(name: EnglishParser.capitalizedFirst(name), amount: amount, quantity: quantity)
    }

    private static func stripFillers(_ words: [String]) -> [String] {
        var result = words
        while let first = result.first, EnglishVocabulary.leadingFillers.contains(first) { result.removeFirst() }
        // 兩個字的贅詞：「picked up」「a couple」
        if result.count >= 2, result[0] == "picked", result[1] == "up" { result.removeFirst(2) }
        return result
    }

    /// 和中文解析相同的總額規則：
    /// - 有總額：扣掉已知金額，餘額平均分給缺金額的品項（標示分配）
    /// - 沒總額、只有最後一項有金額：當作整組的組合價（「a burger and fries 150」）
    private static func allocate(_ input: [Slot], total: Int?) -> Extraction {
        var slots = input
        // 只講金額的片段（「…, 95」）合併成總額
        var total = total
        if let index = slots.lastIndex(where: { $0.name.isEmpty }), let amount = slots[index].amount, slots.count > 1, total == nil {
            total = amount
            slots.remove(at: index)
        }
        var comboTotal: Int?
        if total == nil, slots.count >= 2, let last = slots.last, let amount = last.amount,
           slots.dropLast().allSatisfy({ $0.amount == nil }) {
            comboTotal = amount
            for (index, share) in zip(slots.indices, Allocation.split(total: amount, count: slots.count)) {
                slots[index].amount = share
                slots[index].isAllocated = true
            }
        }
        var mismatch: Int?
        if let total {
            let unmatched = slots.indices.filter { slots[$0].amount == nil }
            if slots.isEmpty {
                slots.append(Slot(name: "", amount: total, quantity: 1))
            } else if !unmatched.isEmpty {
                let known = slots.compactMap(\.amount).reduce(0, +)
                let remainder = total - known
                if remainder > 0 {
                    for (index, share) in zip(unmatched, Allocation.split(total: remainder, count: unmatched.count)) {
                        slots[index].amount = share
                        slots[index].isAllocated = unmatched.count > 1 || known > 0
                    }
                } else {
                    mismatch = known
                }
            }
        }
        let items = slots.map {
            ParsedItem(name: $0.name, amount: $0.amount, quantity: $0.quantity, isAllocated: $0.isAllocated)
        }
        return Extraction(
            items: items,
            sharedTotal: total ?? comboTotal,
            sharedTotalCoversAll: total != nil,
            mismatchKnownAmount: mismatch
        )
    }
}
