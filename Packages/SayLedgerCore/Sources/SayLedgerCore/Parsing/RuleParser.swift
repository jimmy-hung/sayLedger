import Foundation

/// 規則引擎：一句話 → 確認卡草稿。純函式、同步、毫秒等級，永遠不會卡住。
///
/// 處理順序很重要：
/// 正規化 → 日期 → 中文金額 → 轉帳 → 付款方式 → 商家 → 總額 → 收入判斷 → 品項 → 分類
public enum RuleParser {
    public static let maxLength = 300
    public static let maxItems = 10

    /// 記帳解析語言。
    public enum Language: String, Sendable {
        case chinese
        case english
    }

    /// 決定用哪個解析器：句子有中文字就用中文，有英文字母就用英文；只有數字時用使用者設定的語言。
    /// 這樣切換語言設定前後打的字都能正確解析（例如英文設定下打「午餐180」）。
    public static func detectLanguage(_ text: String, preferred: Language) -> Language {
        if text.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }) {
            return .chinese
        }
        if text.unicodeScalars.contains(where: { ("a"..."z").contains(Character($0)) || ("A"..."Z").contains(Character($0)) }) {
            return .english
        }
        return preferred
    }

    public static func parse(_ input: String, context: ParseContext) -> ParseDraft {
        let prepared = prepare(input, context: context)
        let payments = PaymentExtractor(accountNames: context.accountNames)
        if let transfer = parseTransfer(prepared.text, payments: payments, day: prepared.day, rawText: input) {
            return transfer
        }
        return parseBody(prepared.text, day: prepared.day, warnings: prepared.warnings, rawText: input, context: context)
    }

    /// 一句話提到多個地點（「在全家買咖啡45，再去全聯買衛生紙199」）時，依地點切成多段，每段各自一份草稿。
    ///
    /// - 每段有自己的商家、品項與付款方式（付款方式只看該段段尾）。
    /// - 只有最後一段講付款方式時，視為整句共用，套用到每一段（沿用「句尾講一次套用整組」）。
    /// - 日期、收入／支出整句共用。
    /// - 只有一個地點時，結果與 `parse` 完全相同（回傳單一元素）。
    public static func parseSegments(_ input: String, context: ParseContext, language: Language = .chinese) -> [ParseDraft] {
        if detectLanguage(input, preferred: language) == .english {
            return EnglishParser.parseSegments(input, context: context)
        }
        let prepared = prepare(input, context: context)
        let payments = PaymentExtractor(accountNames: context.accountNames)
        if let transfer = parseTransfer(prepared.text, payments: payments, day: prepared.day, rawText: input) {
            return [transfer]
        }
        let pieces = StoreSegmenter(customAliases: context.merchantAliases).split(prepared.text)
        guard pieces.count >= 2 else {
            // 用切段器處理過的文字：「然後去買麵包」沒有新地點時已被改寫成「在買麵包」併回，品名不會殘留「去」
            let text = pieces.first ?? prepared.text
            return [parseBody(text, day: prepared.day, warnings: prepared.warnings, rawText: input, context: context)]
        }
        var drafts = pieces.enumerated().map { index, piece in
            parseBody(piece, day: prepared.day, warnings: index == 0 ? prepared.warnings : [], rawText: input, context: context)
        }
        let namedPayments = drafts.map(\.paymentName)
        if let last = drafts.last, last.paymentName != nil, namedPayments.dropLast().allSatisfy({ $0 == nil }) {
            for index in drafts.indices {
                drafts[index].paymentName = last.paymentName
                drafts[index].isNewPayment = last.isNewPayment
            }
        }
        return drafts
    }

    /// 截斷 → 正規化 → 日期 → 中文金額。整句只做一次，切段前完成，日期才會套用到每一段。
    private static func prepare(_ input: String, context: ParseContext) -> (text: String, day: DayKey, warnings: [ParseWarning]) {
        var warnings: [ParseWarning] = []
        var text = input
        if text.count > maxLength {
            text = String(text.prefix(maxLength))
            warnings.append(.truncatedText)
        }
        text = TextNormalizer.normalizeForParsing(text)
        let dated = DateExtractor(today: context.today, calendar: context.calendar).extract(from: text)
        return (ItemExtractor.convertChineseAmounts(dated.rest), dated.day, warnings)
    }

    /// 付款方式 → 商家 → 總額 → 收入判斷 → 品項 → 分類。
    private static func parseBody(
        _ text: String, day: DayKey, warnings initialWarnings: [ParseWarning], rawText input: String,
        context: ParseContext
    ) -> ParseDraft {
        var warnings = initialWarnings
        let payments = PaymentExtractor(accountNames: context.accountNames)
        let trimmedTail = text.trimmingCharacters(in: CharacterSet(charactersIn: ",、; "))
        let payment = payments.extract(from: trimmedTail)
        let merchantResult = MerchantExtractor(customAliases: context.merchantAliases).extract(from: payment.rest)
        let totalResult = ItemExtractor.extractTotal(from: merchantResult.rest)
        // 收入判斷看整句原文（切段後也一樣），避免「薪水」只出現在某一段時其他段被當成支出
        let kind: TransactionKind = BuiltinVocabulary.incomeKeywords.contains { input.contains($0) } ? .income : .expense
        var extracted = ItemExtractor.extractItems(
            from: totalResult.rest, total: totalResult.total, totalCoversAll: totalResult.coversAll
        )

        if extracted.items.count > maxItems {
            extracted.items = Array(extracted.items.prefix(maxItems))
            warnings.append(.tooManyItems)
        }
        if extracted.items.isEmpty {
            warnings.append(.nothingFound)
        }
        if let known = extracted.mismatchKnownAmount, let total = extracted.sharedTotal {
            warnings.append(.totalTooSmall(total: total, knownAmount: known))
        }

        let sharedTotal = extracted.items.count >= 2 ? extracted.sharedTotal : nil

        let classifier = CategoryClassifier(
            expenseCategories: context.expenseCategories,
            incomeCategories: context.incomeCategories,
            learned: context.learnedCategories
        )
        let items = extracted.items.map { item in
            var classified = item
            classified.categoryName = classifier.classify(itemName: item.name, merchant: merchantResult.merchant, kind: kind)
            return classified
        }

        return ParseDraft(
            kind: kind,
            day: day,
            merchant: merchantResult.merchant,
            paymentName: payment.name,
            isNewPayment: payment.isNew,
            transferToName: nil,
            isNewTransferTo: false,
            items: items,
            memo: extracted.memo,
            tagNames: matchTags(in: input, tagNames: context.tagNames),
            rawText: input,
            warnings: warnings,
            sharedTotal: sharedTotal,
            sharedTotalCoversAll: sharedTotal != nil && extracted.sharedTotalCoversAll
        )
    }

    /// 「從銀行帳戶轉5000到現金」。轉帳不計入收支統計。
    private static func parseTransfer(_ text: String, payments: PaymentExtractor, day: DayKey, rawText: String) -> ParseDraft? {
        let pattern = "^從?(.+?)轉(?:帳)?([0-9]+)(?:塊錢|元|塊)?(?:到|去|進|給)(.+)$"
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ",、; "))
        guard let match = RegexHelper.firstMatch(pattern, in: trimmed),
              let fromRaw = match.group(1), let toRaw = match.group(3),
              let amount = match.group(2).flatMap({ Int($0) }),
              toRaw != "我" else { return nil }
        let from = payments.resolve(fromRaw)
        let destination = payments.resolve(toRaw)
        return ParseDraft(
            kind: .transfer,
            day: day,
            merchant: nil,
            paymentName: from.name,
            isNewPayment: from.isNew,
            transferToName: destination.name,
            isNewTransferTo: destination.isNew,
            items: [ParsedItem(name: "轉帳", amount: amount)],
            memo: "",
            tagNames: [],
            rawText: rawText,
            warnings: []
        )
    }

    /// 句子裡提到既有標籤就帶入，最多 3 個。
    private static func matchTags(in text: String, tagNames: [String]) -> [String] {
        Array(tagNames.filter { !$0.isEmpty && text.contains($0) }.prefix(3))
    }
}
