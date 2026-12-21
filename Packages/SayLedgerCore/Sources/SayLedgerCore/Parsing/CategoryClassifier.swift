import Foundation

/// 逐項判斷分類。優先順序：使用者學習偏好 → 內建關鍵字（取最長命中）→「其他」。
/// 只會回傳使用者帳本裡存在的分類名稱。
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

        let table = kind == .income ? Self.incomeKeywords : Self.expenseKeywords
        let haystack = itemName + " " + (merchant ?? "")
        var best: (category: String, length: Int)?
        for (category, keywords) in table where available.contains(category) {
            for keyword in keywords where haystack.range(of: keyword, options: .caseInsensitive) != nil {
                if keyword.count > (best?.length ?? 0) { best = (category, keyword.count) }
            }
        }
        if let best { return best.category }
        return fallback(for: kind, available: available)
    }

    private func fallback(for kind: TransactionKind, available: [String]) -> String {
        let preferred = kind == .income ? "其他收入" : "其他"
        if available.contains(preferred) { return preferred }
        return available.last ?? preferred
    }
}
