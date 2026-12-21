import Foundation

/// 逐項判斷分類。優先順序：使用者學習偏好 → 內建關鍵字（取最長命中）→「其他」。
/// 只會回傳使用者帳本裡存在的分類名稱。
///
/// 關鍵字表的鍵是分類代號（中文預設名稱），比對時透過 `DefaultNames` 換成帳本裡的實際名稱，
/// 所以英文帳本（Food、Transport…）也能正確分類。英文關鍵字以「整個單字」比對。
public struct CategoryClassifier: Sendable {
    public let expenseCategories: [String]
    public let incomeCategories: [String]
    public let learned: [String: String]

    public init(expenseCategories: [String], incomeCategories: [String], learned: [String: String] = [:]) {
        self.expenseCategories = expenseCategories
        self.incomeCategories = incomeCategories
        self.learned = learned
    }

    static let expenseKeywords: [String: [String]] = [
        "飲食": [
            "餐", "麵", "飯", "便當", "咖啡", "拿鐵", "茶", "奶茶", "珍奶", "飲料", "吐司", "蛋餅", "薯片", "薯餅",
            "牛奶", "麵包", "蛋糕", "水果", "零食", "漢堡", "披薩", "火鍋", "壽司", "湯", "粥", "餅", "酒",
            "果汁", "可樂", "早午餐", "宵夜", "下午茶", "鬆餅", "滷味", "雞排", "鹹酥雞", "飯糰", "三明治", "豆漿",
            "冰拿", "熱拿", "美式", "冰美", "熱美", "卡布", "奶昔", "豆花", "關東煮", "茶葉蛋", "沙拉", "地瓜", "麵線"
        ],
        "交通": ["高鐵", "捷運", "公車", "計程車", "Uber", "加油", "油錢", "停車", "台鐵", "火車", "機票", "客運", "車票"],
        "購物": ["衣服", "褲", "鞋", "耳機", "手機", "電腦", "包包", "外套", "配件", "手錶"],
        "日用品": ["衛生紙", "膠帶", "電池", "洗髮", "沐浴", "牙膏", "牙刷", "洗衣", "清潔", "垃圾袋", "面紙", "濕紙巾"],
        "居住": ["房租", "水費", "電費", "瓦斯", "網路費", "管理費", "家具"],
        "娛樂": ["電影", "遊戲", "KTV", "唱歌", "演唱會", "門票", "展覽"],
        "醫療": ["看醫生", "掛號", "藥", "診所", "醫院", "牙醫"],
        "教育": ["書", "課程", "學費", "補習", "講座"],
        "人際": ["紅包", "禮物", "請客", "禮金"],
        "家庭": ["孝親", "家用", "保母"],
        "訂閱": ["Netflix", "Spotify", "iCloud", "YouTube", "訂閱", "ChatGPT", "Claude", "Disney"]
    ]

    /// 英文關鍵字（整字比對，不分大小寫；複數形另外列出）。
    static let englishExpenseKeywords: [String: [String]] = [
        "飲食": [
            "coffee", "latte", "americano", "cappuccino", "espresso", "mocha", "tea", "milk tea", "boba", "bubble tea",
            "breakfast", "brunch", "lunch", "dinner", "supper", "snack", "snacks", "meal", "food", "burger", "burgers",
            "pizza", "sandwich", "sandwiches", "noodle", "noodles", "rice", "sushi", "ramen", "salad", "bread", "cake",
            "donut", "donuts", "bagel", "bagels", "juice", "soda", "coke", "beer", "wine", "drink", "drinks", "dessert",
            "ice cream", "fries", "chicken", "steak", "pasta", "taco", "tacos", "burrito", "smoothie", "cookie", "cookies",
            "fruit", "fruits", "egg", "eggs", "dumpling", "dumplings", "pho", "curry", "nasi lemak", "roti", "satay",
            "kopi", "teh", "milk", "groceries", "takeout", "delivery", "water", "cereal", "yogurt", "chocolate", "candy"
        ],
        "交通": [
            "taxi", "uber", "grab", "lyft", "bus", "train", "subway", "metro", "mrt", "lrt", "bts", "gas", "fuel",
            "petrol", "parking", "toll", "flight", "airfare", "fare", "hsr", "ferry", "scooter"
        ],
        "購物": [
            "clothes", "shirt", "t-shirt", "pants", "jeans", "shoes", "sneakers", "jacket", "dress", "bag", "headphones",
            "earphones", "earbuds", "phone", "laptop", "watch", "accessories", "hat", "socks"
        ],
        "日用品": [
            "toilet paper", "tissue", "tissues", "shampoo", "soap", "toothpaste", "toothbrush", "detergent", "laundry",
            "cleaning", "battery", "batteries", "trash bags", "paper towels", "body wash", "conditioner", "razor"
        ],
        "居住": ["rent", "electricity", "electric bill", "water bill", "gas bill", "internet", "wifi", "utilities", "furniture"],
        "娛樂": ["movie", "movies", "cinema", "game", "games", "concert", "karaoke", "ktv", "show", "museum", "exhibition"],
        "醫療": ["doctor", "clinic", "hospital", "medicine", "pharmacy", "dentist", "meds", "pills", "vitamins"],
        "教育": ["book", "books", "course", "tuition", "class", "lesson", "lessons", "school", "textbook"],
        "人際": ["gift", "gifts", "present", "red envelope", "treat", "wedding"],
        "家庭": ["family", "allowance", "parents", "babysitter", "daycare"],
        "訂閱": ["netflix", "spotify", "icloud", "youtube", "subscription", "chatgpt", "claude", "disney"]
    ]

    static let englishIncomeKeywords: [String: [String]] = [
        "薪資": ["salary", "paycheck", "payday", "wage", "wages", "got paid"],
        "獎金": ["bonus"],
        "投資": ["interest", "dividend", "dividends"],
        "兼職": ["freelance", "side gig", "side job", "gig"],
        "退款": ["refund", "refunded", "reimbursement", "cashback"]
    ]

    static let incomeKeywords: [String: [String]] = [
        "薪資": ["薪水", "薪資", "發薪"],
        "獎金": ["獎金", "年終", "分紅"],
        "投資": ["利息", "股利", "股息", "配息"],
        "兼職": ["兼職", "外快", "接案"],
        "退款": ["退款", "退費", "退貨"]
    ]

    public func classify(itemName: String, merchant: String?, kind: TransactionKind) -> String {
        let available = kind == .income ? incomeCategories : expenseCategories
        if let exact = learned[itemName], available.contains(exact) { return exact }
        if let partial = learned
            .filter({ $0.key.count >= 2 && itemName.contains($0.key) && available.contains($0.value) })
            .max(by: { $0.key.count < $1.key.count }) {
            return partial.value
        }

        let tables = kind == .income
            ? [Self.incomeKeywords, Self.englishIncomeKeywords]
            : [Self.expenseKeywords, Self.englishExpenseKeywords]
        // 品名優先；品名對不到才看商家（「tea at subway station」是飲料不是交通）
        if let match = bestMatch(in: itemName, tables: tables, available: available) { return match }
        if let merchant, let match = bestMatch(in: merchant, tables: tables, available: available) { return match }
        return fallback(for: kind, available: available)
    }

    /// 取最長命中的關鍵字所屬分類。
    private func bestMatch(in haystack: String, tables: [[String: [String]]], available: [String]) -> String? {
        var best: (category: String, length: Int)?
        for table in tables {
            for (canonical, keywords) in table {
                guard let category = DefaultNames.existing(canonical, in: available) else { continue }
                for keyword in keywords where Self.contains(haystack, keyword: keyword) {
                    if keyword.count > (best?.length ?? 0) { best = (category, keyword.count) }
                }
            }
        }
        return best?.category
    }

    /// 中文關鍵字用子字串比對；英文（純 ASCII）要整個單字相符，避免「tea」命中「steak」。
    static func contains(_ haystack: String, keyword: String) -> Bool {
        guard keyword.allSatisfy(\.isASCII) else {
            return haystack.range(of: keyword, options: .caseInsensitive) != nil
        }
        let escaped = NSRegularExpression.escapedPattern(for: keyword)
        // 允許複數：coffee → coffees、sandwich → sandwiches
        return RegexHelper.firstMatch("(?<![A-Za-z])\(escaped)(?:s|es)?(?![A-Za-z])", in: haystack, caseInsensitive: true) != nil
    }

    private func fallback(for kind: TransactionKind, available: [String]) -> String {
        let preferred = kind == .income ? "其他收入" : "其他"
        if let existing = DefaultNames.existing(preferred, in: available) { return existing }
        return available.last ?? preferred
    }
}
