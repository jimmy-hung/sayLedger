import Foundation
import SayLedgerCore
import SwiftData

// MARK: - 備份格式（隨口記自己的 JSON 格式，version 1）

nonisolated struct BackupDocument: Codable {
    var version = 1
    var exportedAt: Date
    var accounts: [AccountDTO]
    var categories: [CategoryDTO]
    var tags: [TagDTO]
    var budgets: [BudgetDTO]
    var parseRules: [ParseRuleDTO]
    var transactions: [TransactionDTO]
}

nonisolated struct AccountDTO: Codable {
    var id: UUID
    var name: String
    var kind: String
    var colorHex: String
    var initialBalance: Int
    var includeInTotal: Bool
    var isAutoCreated: Bool
    var sortOrder: Int
    var archived: Bool
}

nonisolated struct CategoryDTO: Codable {
    var id: UUID
    var name: String
    var type: String
    var icon: String
    var colorHex: String
    var sortOrder: Int
    var archived: Bool
}

nonisolated struct TagDTO: Codable {
    var id: UUID
    var name: String
    var colorHex: String
}

nonisolated struct BudgetDTO: Codable {
    var categoryID: UUID?
    var amount: Int
}

nonisolated struct ParseRuleDTO: Codable {
    var keyword: String
    var categoryID: UUID?
    var hitCount: Int
}

nonisolated struct TransactionDTO: Codable {
    var id: UUID
    var kind: String
    var amount: Int
    var quantity: Int
    var isAllocatedAmount: Bool
    var dayKey: Int
    var itemName: String
    var merchant: String
    var memo: String
    var groupID: UUID?
    var source: String
    var rawText: String
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var categoryID: UUID?
    var accountID: UUID?
    var toAccountID: UUID?
    var tagIDs: [UUID]
}

nonisolated enum BackupError: LocalizedError {
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): String(localized: "不支援的備份版本：\(version)", bundle: .l10n)
        }
    }
}

/// 匯出 CSV／JSON 與 JSON 還原。備份不含圖片（MVP 尚無圖片功能）。
enum BackupService {
    static func makeDocument(_ context: ModelContext) -> BackupDocument {
        let accounts = (try? context.fetch(FetchDescriptor<LedgerAccount>())) ?? []
        let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        let tags = (try? context.fetch(FetchDescriptor<LedgerTag>())) ?? []
        let budgets = (try? context.fetch(FetchDescriptor<LedgerBudget>())) ?? []
        let rules = (try? context.fetch(FetchDescriptor<ParseRule>())) ?? []
        let transactions = (try? context.fetch(FetchDescriptor<LedgerTransaction>())) ?? []

        return BackupDocument(
            exportedAt: .now,
            accounts: accounts.map {
                AccountDTO(id: $0.id, name: $0.name, kind: $0.kindRaw, colorHex: $0.colorHex, initialBalance: $0.initialBalance,
                           includeInTotal: $0.includeInTotal, isAutoCreated: $0.isAutoCreated, sortOrder: $0.sortOrder,
                           archived: $0.archived)
            },
            categories: categories.map {
                CategoryDTO(id: $0.id, name: $0.name, type: $0.typeRaw, icon: $0.icon, colorHex: $0.colorHex,
                            sortOrder: $0.sortOrder, archived: $0.archived)
            },
            tags: tags.map { TagDTO(id: $0.id, name: $0.name, colorHex: $0.colorHex) },
            budgets: budgets.map { BudgetDTO(categoryID: $0.categoryID, amount: $0.amount) },
            parseRules: rules.map { ParseRuleDTO(keyword: $0.keyword, categoryID: $0.categoryID, hitCount: $0.hitCount) },
            transactions: transactions.map(makeDTO)
        )
    }

    private static func makeDTO(_ transaction: LedgerTransaction) -> TransactionDTO {
        TransactionDTO(
            id: transaction.id, kind: transaction.kindRaw, amount: transaction.amount, quantity: transaction.quantity,
            isAllocatedAmount: transaction.isAllocatedAmount, dayKey: transaction.dayKey, itemName: transaction.itemName,
            merchant: transaction.merchant, memo: transaction.memo, groupID: transaction.groupID,
            source: transaction.sourceRaw, rawText: transaction.rawText, createdAt: transaction.createdAt,
            updatedAt: transaction.updatedAt, deletedAt: transaction.deletedAt, categoryID: transaction.category?.id,
            accountID: transaction.account?.id, toAccountID: transaction.toAccount?.id,
            tagIDs: transaction.tagList.map(\.id)
        )
    }

    static func exportJSON(_ context: ModelContext) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(makeDocument(context))
        let url = exportURL(extension: "json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func exportCSV(_ context: ModelContext) throws -> URL {
        let descriptor = FetchDescriptor<LedgerTransaction>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\LedgerTransaction.dayKey), SortDescriptor(\LedgerTransaction.createdAt)]
        )
        let transactions = try context.fetch(descriptor)
        var lines = [String(localized: "日期,類型,品項,數量,金額,分配金額,分類,付款帳戶,轉入帳戶,商家,標籤,備註", bundle: .l10n)]
        for transaction in transactions {
            let fields = [
                transaction.day.description,
                transaction.kind.localizedName,
                transaction.itemName,
                String(transaction.quantity),
                String(transaction.amount),
                transaction.isAllocatedAmount ? String(localized: "是", bundle: .l10n) : "",
                transaction.category?.name ?? "",
                transaction.account?.name ?? "",
                transaction.toAccount?.name ?? "",
                transaction.merchant,
                transaction.tagList.map(\.name).joined(separator: "|"),
                transaction.memo
            ]
            lines.append(fields.map(csvEscape).joined(separator: ","))
        }
        // 加 BOM，Excel 開啟繁體中文才不會亂碼
        let content = "\u{FEFF}" + lines.joined(separator: "\n")
        let url = exportURL(extension: "csv")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// 用備份覆蓋目前所有資料。回傳還原的交易筆數。
    @discardableResult
    static func restore(from data: Data, into context: ModelContext) throws -> Int {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(BackupDocument.self, from: data)
        guard document.version == 1 else { throw BackupError.unsupportedVersion(document.version) }

        try deleteAll(context)

        var accounts: [UUID: LedgerAccount] = [:]
        for dto in document.accounts {
            let account = LedgerAccount(name: dto.name, kind: AccountKind(rawValue: dto.kind) ?? .other,
                                        colorHex: dto.colorHex, sortOrder: dto.sortOrder)
            account.id = dto.id
            account.initialBalance = dto.initialBalance
            account.includeInTotal = dto.includeInTotal
            account.isAutoCreated = dto.isAutoCreated
            account.archived = dto.archived
            context.insert(account)
            accounts[dto.id] = account
        }

        var categories: [UUID: LedgerCategory] = [:]
        for dto in document.categories {
            let category = LedgerCategory(name: dto.name, type: CategoryType(rawValue: dto.type) ?? .expense,
                                          icon: dto.icon, colorHex: dto.colorHex, sortOrder: dto.sortOrder)
            category.id = dto.id
            category.archived = dto.archived
            context.insert(category)
            categories[dto.id] = category
        }

        var tags: [UUID: LedgerTag] = [:]
        for dto in document.tags {
            let tag = LedgerTag(name: dto.name)
            tag.id = dto.id
            tag.colorHex = dto.colorHex
            context.insert(tag)
            tags[dto.id] = tag
        }

        document.budgets.forEach { context.insert(LedgerBudget(categoryID: $0.categoryID, amount: $0.amount)) }
        for dto in document.parseRules {
            let rule = ParseRule(keyword: dto.keyword, categoryID: dto.categoryID)
            rule.hitCount = dto.hitCount
            context.insert(rule)
        }

        for dto in document.transactions {
            let transaction = LedgerTransaction(kind: TransactionKind(rawValue: dto.kind) ?? .expense,
                                                amount: dto.amount, dayKey: dto.dayKey, itemName: dto.itemName)
            context.insert(transaction)
            transaction.id = dto.id
            transaction.quantity = dto.quantity
            transaction.isAllocatedAmount = dto.isAllocatedAmount
            transaction.merchant = dto.merchant
            transaction.memo = dto.memo
            transaction.groupID = dto.groupID
            transaction.sourceRaw = dto.source
            transaction.rawText = dto.rawText
            transaction.createdAt = dto.createdAt
            transaction.updatedAt = dto.updatedAt
            transaction.deletedAt = dto.deletedAt
            transaction.category = dto.categoryID.flatMap { categories[$0] }
            transaction.account = dto.accountID.flatMap { accounts[$0] }
            transaction.toAccount = dto.toAccountID.flatMap { accounts[$0] }
            transaction.tags = dto.tagIDs.compactMap { tags[$0] }
        }

        try context.save()
        return document.transactions.count
    }

    private static func deleteAll(_ context: ModelContext) throws {
        try context.fetch(FetchDescriptor<LedgerTransaction>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<LedgerAccount>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<LedgerCategory>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<LedgerTag>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<LedgerBudget>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<ParseRule>()).forEach { context.delete($0) }
        try context.save()
    }

    private static func csvEscape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func exportURL(extension fileExtension: String) -> URL {
        let stamp = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.omitted))
        let fileName = String(localized: "隨口記備份_\(stamp).\(fileExtension)", bundle: .l10n)
        return FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    }
}
