import Foundation

/// 交易類型。轉帳不計入收支統計，只影響帳戶餘額。
public enum TransactionKind: String, CaseIterable, Codable, Sendable {
    case expense
    case income
    case transfer

    public var displayName: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "轉帳"
        }
    }
}

/// 交易來源，用來追蹤資料是怎麼進來的。
public enum TransactionSource: String, Codable, Sendable {
    case manual
    case voice
    case text
    case importFile = "import"
}
