import Foundation

/// 規則引擎：一句話 → 確認卡草稿。純函式、同步、毫秒等級，永遠不會卡住。
///
/// 處理順序很重要：
/// 正規化 → 日期 → 中文金額 → 轉帳 → 付款方式 → 商家 → 總額 → 收入判斷 → 品項 → 分類
public enum RuleParser {
    public static let maxLength = 300
    public static let maxItems = 10

    public static func parse(_ input: String, context: ParseContext) -> ParseDraft {
        var warnings: [ParseWarning] = []
        var text = input
        if text.count > maxLength {
            text = String(text.prefix(maxLength))
            warnings.append(.truncatedText)
        }

        text = TextNormalizer.normalizeForParsing(text)
        let dated = DateExtractor(today: context.today, calendar: context.calendar).extract(from: text)
        text = ItemExtractor.convertChineseAmounts(dated.rest)

        let payments = PaymentExtractor(accountNames: context.accountNames)
        if let transfer = parseTransfer(text, payments: payments, day: dated.day, rawText: input) {
            return transfer
        }

        let trimmedTail = text.trimmingCharacters(in: CharacterSet(charactersIn: ",、; "))
        let payment = payments.extract(from: trimmedTail)
        let merchantResult = MerchantExtractor(customAliases: context.merchantAliases).extract(from: payment.rest)
        let totalResult = ItemExtractor.extractTotal(from: merchantResult.rest)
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
            day: dated.day,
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
