import Foundation

/// 解析時需要的帳本現況（帳戶、分類、學習偏好…）。
public struct ParseContext: Sendable {
    public var today: DayKey
    public var calendar: Calendar
    public var accountNames: [String]
    public var expenseCategories: [String]
    public var incomeCategories: [String]
    public var tagNames: [String]
    /// 使用者自訂商家別名：別名 → 正規名稱。
    public var merchantAliases: [String: String]
    /// 學習偏好：品名 → 分類名稱。
    public var learnedCategories: [String: String]

    public init(
        today: DayKey,
        calendar: Calendar = .current,
        accountNames: [String],
        expenseCategories: [String],
        incomeCategories: [String],
        tagNames: [String] = [],
        merchantAliases: [String: String] = [:],
        learnedCategories: [String: String] = [:]
    ) {
        self.today = today
        self.calendar = calendar
        self.accountNames = accountNames
        self.expenseCategories = expenseCategories
        self.incomeCategories = incomeCategories
        self.tagNames = tagNames
        self.merchantAliases = merchantAliases
        self.learnedCategories = learnedCategories
    }
}

public struct ParsedItem: Sendable, Equatable {
    public var name: String
    /// nil 代表使用者沒講金額，確認卡必須紅框提示補上。
    public var amount: Int?
    public var quantity: Int
    /// 由總額分配出來的金額，介面要標示「分配金額，可修改」。
    public var isAllocated: Bool
    public var categoryName: String

    public init(name: String, amount: Int?, quantity: Int = 1, isAllocated: Bool = false, categoryName: String = "") {
        self.name = name
        self.amount = amount
        self.quantity = quantity
        self.isAllocated = isAllocated
        self.categoryName = categoryName
    }
}

public enum ParseWarning: Sendable, Equatable {
    /// 超過 300 字，後面被截掉。
    case truncatedText
    /// 超過 10 個品項，只保留前 10 個。
    case tooManyItems
    /// 找不到任何品項或金額。
    case nothingFound
    /// 講的總額比已標價品項的合計還少，缺金額的品項無法分配。
    case totalTooSmall(total: Int, knownAmount: Int)
}

/// 解析結果草稿。永遠不會直接寫入帳本，必須經過確認卡。
public struct ParseDraft: Sendable, Equatable {
    public var kind: TransactionKind
    public var day: DayKey
    public var merchant: String?
    /// 付款方式（轉帳時為轉出帳戶）。nil 代表沒講；解析層不套預設值，由 App 決定（目前預設現金）。
    public var paymentName: String?
    /// 付款方式是不是帳本裡還沒有的新名稱（存入時自動新增）。
    public var isNewPayment: Bool
    /// 轉帳的轉入帳戶。
    public var transferToName: String?
    public var isNewTransferTo: Bool
    public var items: [ParsedItem]
    public var memo: String
    public var tagNames: [String]
    public var rawText: String
    public var warnings: [ParseWarning]
    /// 多個品項共用的總額（「共95」或「A加B95」）。有值時 App 會先讓使用者選擇哪些品項要合併成一筆。
    public var sharedTotal: Int?
    /// 總額是否涵蓋整句所有品項（句尾的「總共130」）。
    public var sharedTotalCoversAll: Bool = false

    public var needsPaymentMethod: Bool { paymentName == nil }
    public var hasMissingAmount: Bool { items.contains { $0.amount == nil } }
    public var totalAmount: Int { items.compactMap(\.amount).reduce(0, +) }
}
