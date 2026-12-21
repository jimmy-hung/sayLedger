import Foundation

/// 內建詞彙。之後要擴充口語變體，優先改這裡並補測試。
enum BuiltinVocabulary {
    /// 量詞：數字後面接量詞代表「數量」而不是「金額」。
    static let measureWords: Set<Character> = Set("杯包個瓶盒份碗張件條雙支罐顆片盤串組袋台隻本捲")

    /// 金額後面可能接的貨幣字，依長度排序（先比對長的）。
    static let currencySuffixes = ["塊錢", "元", "塊", "圓"]

    /// 子句分隔符（全形已先轉半形）。
    static let separators: Set<Character> = [",", "、", ";", "。"]

    /// 名字裡含中文數字的店名或品項，不可轉成金額。
    static let numeralNameExceptions = ["五十嵐", "八方雲集", "一蘭", "四海遊龍", "三商巧福", "九九"]

    /// 商家別名 → 正規名稱。
    static let merchantAliases: [String: [String]] = [
        "7-ELEVEN": ["7-ELEVEN", "7-11", "711", "seven", "小七", "小7", "統一超商"],
        "全家便利商店": ["全家便利商店", "FamilyMart", "全家"],
        "萊爾富": ["萊爾富", "Hi-Life"],
        "全聯": ["全聯福利中心", "全聯"],
        "康是美": ["康是美"],
        "屈臣氏": ["屈臣氏"],
        "星巴克": ["星巴克", "Starbucks"],
        "麥當勞": ["麥當勞", "麥當當"],
        "路易莎": ["路易莎", "Louisa"],
        "好市多": ["好市多", "Costco"]
    ]

    /// 付款方式別名 → 正規名稱。
    static let paymentAliases: [String: [String]] = [
        "現金": ["現金", "付現"],
        "銀行帳戶": ["銀行帳戶", "銀行", "轉帳", "匯款"],
        "悠遊卡": ["悠遊卡"],
        "悠遊付": ["悠遊付"],
        "一卡通": ["一卡通", "iPASS"],
        "iPASS MONEY": ["iPASS MONEY", "一卡通MONEY"],
        "街口支付": ["街口支付", "街口Pay", "JKOPay", "街口"],
        "LINE Pay": ["LINE Pay", "LinePay"],
        "Apple Pay": ["Apple Pay", "ApplePay"],
        "Google Pay": ["Google Pay", "GooglePay"],
        "Samsung Pay": ["Samsung Pay", "SamsungPay"],
        "台灣Pay": ["台灣Pay", "台灣 Pay", "TaiwanPay"],
        "全支付": ["全支付"],
        "全盈+PAY": ["全盈+PAY", "全盈PAY", "全盈支付", "全盈"],
        "icash Pay": ["icash Pay", "icashPay", "icash"],
        "Pi 拍錢包": ["Pi 拍錢包", "Pi拍錢包", "拍錢包", "Pi錢包"],
        "中油Pay": ["中油Pay"],
        "信用卡": ["信用卡", "刷卡"]
    ]

    /// 品名本身就以贅字開頭的，不可剝（「和牛」不是「和」+「牛」）。
    static let fillerExceptions = ["和牛", "吃到飽"]

    /// 句子開頭的贅字，會反覆剝除。
    /// 時段只放不會和餐別撞名的（不放「下午」，避免「下午茶」被剝成「茶」）。
    static let leadingFillers = [
        "我", "今天", "剛剛", "剛才", "在", "也", "還", "另外", "又",
        "早上", "上午", "中午", "晚上",
        // 品項之間口語的承接詞：「咖啡45然後買了麵包35」「洗髮精199和牙膏89」
        "然後", "還有", "以及", "加上", "順便", "和", "跟",
        "買了", "買", "點了", "吃了", "喝了", "吃", "喝"
    ]

    /// 品項之間的連接詞。「加」另外處理（兩邊都要 ≥2 字才拆，避免「蛋餅加蛋」被拆開）。
    static let conjunctions = ["還有", "以及", "和", "跟", "配", "與", "及", "+", "&"]

    /// 評論性的片段，不當品項，改放備註。
    static let commentaryPrefixes = ["很", "超", "好", "蠻", "挺", "有點", "真", "太", "不", "滿", "非常"]
    static let commentaryWords = ["好喝", "好吃", "難吃", "難喝", "不錯", "划算", "貴", "便宜"]

    /// 餐別：「午餐牛肉麵」→ 品名「牛肉麵」。
    static let mealPrefixes = ["早午餐", "早餐", "午餐", "晚餐", "宵夜", "下午茶"]

    /// 無意義的殘留片段。
    static let junkFragments: Set<String> = ["入", "存入", "付款", "付", "支付", "用", "刷", "嗶", "元", "塊"]

    /// 注音選字常見的錯字 → 建議。只用來「詢問」，不會自動改。
    static let typoSuggestions: [(original: String, suggestion: String)] = [
        ("賣了", "買了"), ("現今", "現金"), ("線金", "現金"), ("信用咖", "信用卡"), ("悠遊咖", "悠遊卡"),
        ("早參", "早餐"), ("午參", "午餐"), ("晚參", "晚餐"), ("宵液", "宵夜"), ("便噹", "便當"),
        ("付欵", "付款"), ("付寬", "付款"), ("總攻", "總共"), ("一攻", "一共")
    ]

    /// 判定為收入的關鍵字。
    static let incomeKeywords = [
        "薪水", "薪資", "發薪", "獎金", "年終", "還我", "退款", "退費",
        "利息", "股利", "收入", "兼職", "外快", "收到", "給我"
    ]
}
