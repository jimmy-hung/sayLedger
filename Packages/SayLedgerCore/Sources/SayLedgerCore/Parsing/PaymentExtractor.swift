import Foundation

/// 抽出付款方式。規則：句尾講一次就套用整組；沒講就回傳 nil（不可套預設）。
struct PaymentExtractor {
    let accountNames: [String]

    struct Result {
        let name: String?
        let isNew: Bool
        let rest: String
    }

    func extract(from text: String) -> Result {
        // 0. 名稱本身帶「支付／付」的已知付款方式（全支付、街口支付、悠遊付）要先比對，
        //    否則「用全支付」會被下面的「用X支付」切成「全」
        if let known = knownSuffix(of: text), known.hasSuffix("支付") || known.hasSuffix("付") {
            return makeResult(raw: known, rest: Self.droppingPaymentVerb(String(text.dropLast(known.count))))
        }
        // 0b. 已知付款方式 + 付：「現金付」「悠遊卡付的」
        if let match = RegexHelper.firstMatch("(?:付的|付)$", in: text) {
            let head = String(text[..<match.range.lowerBound])
            if let known = knownSuffix(of: head) {
                return makeResult(raw: known, rest: Self.droppingPaymentVerb(String(head.dropLast(known.count))))
            }
        }
        // 1. 用X付款／用X付／用X支付／用X結帳／用X付的
        if let match = RegexHelper.firstMatch("用(.+?)(?:付款|支付|結帳|付的|付錢|付)$", in: text),
           let raw = match.group(1) {
            return makeResult(raw: raw, rest: String(text[..<match.range.lowerBound]))
        }
        // 2. X付款／X付的／X支付（X 不含數字與分隔符）
        if let match = RegexHelper.firstMatch("([^0-9,、;]{1,12}?)(?:付款|付的|支付)$", in: text),
           let raw = match.group(1) {
            let prefix = String(text[..<match.range.lowerBound])
            if let known = knownSuffix(of: raw) {
                let kept = String(raw.dropLast(known.count))
                return makeResult(raw: known, rest: prefix + kept)
            }
            return makeResult(raw: raw, rest: prefix)
        }
        // 3. 存入／入 + 已知帳戶（收入用）
        if let match = RegexHelper.firstMatch("(?:存入|存進|匯入|轉入|入)([^0-9,、;]{1,12})$", in: text),
           let raw = match.group(1), isKnown(raw) {
            return makeResult(raw: raw, rest: String(text[..<match.range.lowerBound]))
        }
        // 4. 句尾直接講已知付款方式：「午餐180現金」
        if let known = knownSuffix(of: text) {
            return makeResult(raw: known, rest: Self.droppingPaymentVerb(String(text.dropLast(known.count))))
        }
        return Result(name: nil, isNew: false, rest: text)
    }

    /// 付款方式前的動詞：「用」「刷」「嗶」（嗶悠遊卡）。
    private static func droppingPaymentVerb(_ text: String) -> String {
        var rest = text
        if rest.hasSuffix("用") || rest.hasSuffix("刷") || rest.hasSuffix("嗶") { rest.removeLast() }
        return rest
    }

    /// 把口語名稱對應到帳本裡的帳戶名稱；對不到就回傳正規化後的新名稱。
    func resolve(_ raw: String) -> (name: String, isNew: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if let existing = accountNames.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return (existing, false)
        }
        for (canonical, aliases) in BuiltinVocabulary.paymentAliases
        where aliases.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            // 帳本可能是其他語言建立的（「Cash」），用多語言名稱對應
            if let existing = DefaultNames.existing(canonical, in: accountNames) {
                return (existing, false)
            }
            return (canonical, true)
        }
        return (trimmed, true)
    }

    private func makeResult(raw: String, rest: String) -> Result {
        let resolved = resolve(raw)
        return Result(name: resolved.name, isNew: resolved.isNew, rest: rest)
    }

    private var knownNames: [String] {
        let aliases = BuiltinVocabulary.paymentAliases.values.flatMap { $0 }
        return Array(Set(accountNames + aliases)).sorted { $0.count > $1.count }
    }

    private func isKnown(_ raw: String) -> Bool {
        knownNames.contains { $0.caseInsensitiveCompare(raw) == .orderedSame }
    }

    private func knownSuffix(of text: String) -> String? {
        let lower = text.lowercased()
        guard let name = knownNames.first(where: { lower.hasSuffix($0.lowercased()) }) else { return nil }
        return String(text.suffix(name.count))
    }
}
