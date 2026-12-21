import Foundation

/// 預設分類與帳戶在各語言的名稱。
///
/// 以中文名稱當「代號」（canonical）：解析器的關鍵字表都對應到代號，
/// 實際回傳時再換成使用者帳本裡的名稱。這樣不管帳本是用哪個語言建立的
/// （中文「飲食」或英文「Food」），解析出來的分類都能對上。
public enum DefaultNames {
    /// 支援的語言代碼，順序同 App 的語言選單。
    public static let languages = ["zh-Hant", "en", "ms", "ja", "ko", "th", "fil", "id"]

    public static let expenseCategories = [
        "飲食", "交通", "購物", "日用品", "居住", "娛樂", "醫療", "教育", "人際", "家庭", "訂閱", "其他"
    ]
    public static let incomeCategories = ["薪資", "獎金", "投資", "兼職", "退款", "其他收入"]

    public static let cash = "現金"
    public static let bankAccount = "銀行帳戶"
    public static let creditCard = "信用卡"
    public static let easyCard = "悠遊卡"

    /// 代號 → 各語言名稱（順序同 `languages`）。
    private static let table: [String: [String]] = [
        // 支出
        "飲食": ["飲食", "Food", "Makanan", "食費", "식비", "อาหาร", "Pagkain", "Makanan"],
        "交通": ["交通", "Transport", "Pengangkutan", "交通", "교통", "การเดินทาง", "Transportasyon", "Transportasi"],
        "購物": ["購物", "Shopping", "Membeli-belah", "買い物", "쇼핑", "ช้อปปิ้ง", "Pamimili", "Belanja"],
        "日用品": ["日用品", "Household", "Barangan rumah", "日用品", "생활용품", "ของใช้ในบ้าน", "Gamit sa bahay", "Kebutuhan rumah"],
        "居住": ["居住", "Housing", "Kediaman", "住居", "주거", "ที่อยู่อาศัย", "Tirahan", "Tempat tinggal"],
        "娛樂": ["娛樂", "Entertainment", "Hiburan", "娯楽", "여가", "บันเทิง", "Libangan", "Hiburan"],
        "醫療": ["醫療", "Medical", "Perubatan", "医療", "의료", "การแพทย์", "Medikal", "Kesehatan"],
        "教育": ["教育", "Education", "Pendidikan", "教育", "교육", "การศึกษา", "Edukasyon", "Pendidikan"],
        "人際": ["人際", "Social", "Sosial", "交際費", "경조사", "สังคม", "Pakikisalamuha", "Sosial"],
        "家庭": ["家庭", "Family", "Keluarga", "家族", "가족", "ครอบครัว", "Pamilya", "Keluarga"],
        "訂閱": ["訂閱", "Subscriptions", "Langganan", "サブスク", "구독", "สมาชิกรายเดือน", "Subscription", "Langganan"],
        "其他": ["其他", "Other", "Lain-lain", "その他", "기타", "อื่นๆ", "Iba pa", "Lainnya"],
        // 收入
        "薪資": ["薪資", "Salary", "Gaji", "給料", "급여", "เงินเดือน", "Sahod", "Gaji"],
        "獎金": ["獎金", "Bonus", "Bonus", "ボーナス", "보너스", "โบนัส", "Bonus", "Bonus"],
        "投資": ["投資", "Investment", "Pelaburan", "投資", "투자", "การลงทุน", "Pamumuhunan", "Investasi"],
        "兼職": ["兼職", "Side job", "Kerja sampingan", "副業", "부업", "งานเสริม", "Raket", "Sampingan"],
        "退款": ["退款", "Refund", "Bayaran balik", "返金", "환불", "เงินคืน", "Refund", "Pengembalian dana"],
        "其他收入": ["其他收入", "Other income", "Pendapatan lain", "その他の収入", "기타 수입", "รายได้อื่นๆ", "Ibang kita", "Pendapatan lain"],
        // 帳戶
        "現金": ["現金", "Cash", "Tunai", "現金", "현금", "เงินสด", "Cash", "Tunai"],
        "銀行帳戶": ["銀行帳戶", "Bank account", "Akaun bank", "銀行口座", "은행 계좌", "บัญชีธนาคาร", "Bank account", "Rekening bank"],
        "信用卡": ["信用卡", "Credit card", "Kad kredit", "クレジットカード", "신용카드", "บัตรเครดิต", "Credit card", "Kartu kredit"],
        "悠遊卡": ["悠遊卡", "EasyCard", "EasyCard", "悠遊カード", "이지카드", "EasyCard", "EasyCard", "EasyCard"]
    ]

    /// 代號在指定語言的名稱；語言不支援時用英文，代號不認得時原樣回傳。
    public static func name(_ canonical: String, language: String) -> String {
        guard let names = table[canonical] else { return canonical }
        let index = languages.firstIndex(of: language) ?? 1
        return names[index]
    }

    /// 代號的所有語言名稱（含代號本身）。
    public static func aliases(of canonical: String) -> [String] {
        table[canonical] ?? [canonical]
    }

    /// 在帳本現有名稱中，找出代表這個代號的那一個（不分大小寫、任何語言都算）。
    public static func existing(_ canonical: String, in names: [String]) -> String? {
        let aliases = aliases(of: canonical)
        return names.first { name in
            aliases.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    /// 新使用者的預設帳戶。中文有悠遊卡；其他語言改成信用卡。
    public static func defaultAccounts(language: String) -> [String] {
        [cash, bankAccount, language == "zh-Hant" ? easyCard : creditCard]
    }
}
