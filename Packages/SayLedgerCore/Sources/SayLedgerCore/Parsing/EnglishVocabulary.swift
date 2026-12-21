import Foundation

/// 英文解析的內建詞彙。要擴充口語說法時優先改這裡並補測試。
enum EnglishVocabulary {
    /// 付款方式：別名（小寫）→（分類代號或品牌鍵, 帳本沒有時新增的英文名稱）。
    /// 代號和中文解析共用（現金、信用卡…），所以中英文帳本都能對上同一個帳戶。
    private static let payments: [(key: String, display: String, aliases: [String])] = [
        (DefaultNames.cash, "Cash", ["cash", "in cash", "paid cash"]),
        (DefaultNames.creditCard, "Credit card", ["credit card", "credit", "card", "my card", "visa", "mastercard", "amex"]),
        (DefaultNames.bankAccount, "Bank account", ["bank", "bank account", "bank transfer", "transfer", "wire"]),
        ("Debit card", "Debit card", ["debit card", "debit"]),
        (DefaultNames.easyCard, "EasyCard", ["easycard", "easy card", "yoyo card"]),
        ("一卡通", "iPASS", ["ipass"]),
        ("街口支付", "JKOPay", ["jkopay", "jko pay", "jko"]),
        ("LINE Pay", "LINE Pay", ["line pay", "linepay"]),
        ("Apple Pay", "Apple Pay", ["apple pay", "applepay"]),
        ("Google Pay", "Google Pay", ["google pay", "googlepay", "gpay"]),
        ("Samsung Pay", "Samsung Pay", ["samsung pay"]),
        ("PayPal", "PayPal", ["paypal"]),
        ("GrabPay", "GrabPay", ["grabpay", "grab pay"]),
        ("GCash", "GCash", ["gcash"]),
        ("Maya", "Maya", ["maya", "paymaya"]),
        ("Touch 'n Go", "Touch 'n Go", ["touch n go", "touch 'n go", "tng", "touchngo"]),
        ("ShopeePay", "ShopeePay", ["shopeepay", "shopee pay"]),
        ("GoPay", "GoPay", ["gopay", "go pay"]),
        ("OVO", "OVO", ["ovo"]),
        ("DANA", "DANA", ["dana"]),
        ("PromptPay", "PromptPay", ["promptpay", "prompt pay"]),
        ("TrueMoney", "TrueMoney", ["truemoney", "true money"]),
        ("PayPay", "PayPay", ["paypay"]),
        ("Kakao Pay", "Kakao Pay", ["kakaopay", "kakao pay"]),
        ("Venmo", "Venmo", ["venmo"])
    ]

    static func paymentCanonical(for raw: String) -> (key: String, display: String)? {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespaces)
        for entry in payments where entry.aliases.contains(lower) {
            return (entry.key, entry.display)
        }
        return nil
    }

    /// 商家：顯示名稱 → 別名（小寫）。
    static let merchantAliases: [String: [String]] = [
        "7-Eleven": ["7-eleven", "7-11", "711", "seven eleven", "seven-eleven", "7 eleven"],
        "FamilyMart": ["familymart", "family mart"],
        "Starbucks": ["starbucks", "starbuck's"],
        "McDonald's": ["mcdonald's", "mcdonalds", "mcdonald", "mcd", "mickey d's"],
        "KFC": ["kfc"],
        "Burger King": ["burger king"],
        "Subway": ["subway"],
        "Domino's": ["domino's", "dominos"],
        "Pizza Hut": ["pizza hut"],
        "Costco": ["costco"],
        "Walmart": ["walmart"],
        "Target": ["target"],
        "IKEA": ["ikea"],
        "Uniqlo": ["uniqlo"],
        "Watsons": ["watsons"],
        "Guardian": ["guardian"],
        "Lawson": ["lawson"],
        "Daiso": ["daiso"],
        "Don Quijote": ["don quijote", "donki"],
        "Louisa Coffee": ["louisa", "louisa coffee"],
        "PX Mart": ["px mart", "pxmart"],
        "Jollibee": ["jollibee"],
        "Tesco": ["tesco"],
        "Lotus's": ["lotus's", "lotuss"],
        "Big C": ["big c"],
        "Indomaret": ["indomaret"],
        "Alfamart": ["alfamart"],
        "99 Speedmart": ["99 speedmart"],
        "Mr DIY": ["mr diy", "mr. diy"],
        "GS25": ["gs25"],
        "CU": ["cu"],
        "Grab": ["grab"],
        "Uber": ["uber"],
        "Shopee": ["shopee"],
        "Lazada": ["lazada"],
        "Amazon": ["amazon"]
    ]

    /// 和一般單字撞名的品牌（subway 也是地鐵、target 也是目標）：前面要有 at／from 才當商家。
    static let ambiguousMerchants: Set<String> = ["Subway", "Target", "Guardian", "Grab", "Uber", "Amazon", "CU", "Big C"]

    /// 數量詞。
    static let quantityWords: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "couple": 2, "pair": 2
    ]

    /// 品名前的贅字（反覆剝除）。數量詞 a／an 不在這裡，交給數量判斷。
    static let leadingFillers: Set<String> = [
        "i", "we", "just", "also", "then", "bought", "buy", "got", "get", "had", "have", "ordered", "order",
        "grabbed", "grab", "paid", "spent", "for", "the", "some", "my", "me", "on", "of", "and", "another",
        "ate", "drank", "purchased", "it", "was", "is"
    ]

    /// 品名後的贅字：「coffee for」→「coffee」。
    static let trailingFillers: Set<String> = [
        "for", "at", "on", "of", "and", "with", "each", "was", "is", "cost", "costs", "into", "to", "in"
    ]

    /// 金額後面接這些字開頭的片語（目的地、場合）不算品名。
    static let prepositions: Set<String> = ["to", "at", "from", "for", "on", "in", "with", "into", "near", "around"]

    static let meals: Set<String> = ["breakfast", "brunch", "lunch", "dinner", "supper", "snack"]

    private static let incomeKeywords = [
        "salary", "paycheck", "payday", "got paid", "wage", "wages", "bonus", "refund", "refunded",
        "reimbursement", "interest", "dividend", "dividends", "income", "earned", "received", "freelance", "cashback"
    ]

    static func isIncome(_ lowercasedText: String) -> Bool {
        incomeKeywords.contains { CategoryClassifier.contains(lowercasedText, keyword: $0) }
    }
}
