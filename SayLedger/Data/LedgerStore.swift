import Foundation
import SayLedgerCore
import SwiftData

/// 帳本的寫入與查詢入口（Repository）。
///
/// View 讀資料多半直接用 `@Query`（自動追蹤變更）；
/// 所有「寫入」與跨模型的運算都集中在這裡，ViewModel 不直接碰 ModelContext。
@Observable
final class LedgerStore {
    let context: ModelContext
    var calendar: Calendar = .current
    /// 新增紀錄後通知（參數是新增的筆數）。廣告頻率由外部決定，資料層不認識廣告。
    @ObservationIgnored var onTransactionsCreated: ((Int) -> Void)?

    init(context: ModelContext) {
        self.context = context
    }

    var today: DayKey { DayKey(Date(), calendar: calendar) }

    // MARK: - 查詢

    func accounts(includeArchived: Bool = false) -> [LedgerAccount] {
        let descriptor = FetchDescriptor<LedgerAccount>(
            sortBy: [SortDescriptor(\LedgerAccount.sortOrder), SortDescriptor(\LedgerAccount.createdAt)]
        )
        let all = (try? context.fetch(descriptor)) ?? []
        return includeArchived ? all : all.filter { !$0.archived }
    }

    func categories(_ type: CategoryType, includeArchived: Bool = false) -> [LedgerCategory] {
        let descriptor = FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\LedgerCategory.sortOrder)])
        let all = (try? context.fetch(descriptor)) ?? []
        return all.filter { $0.type == type && (includeArchived || !$0.archived) }
    }

    func allCategories() -> [LedgerCategory] {
        (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\LedgerCategory.sortOrder)]))) ?? []
    }

    func tags() -> [LedgerTag] {
        (try? context.fetch(FetchDescriptor<LedgerTag>(sortBy: [SortDescriptor(\LedgerTag.name)]))) ?? []
    }

    func category(id: UUID?) -> LedgerCategory? {
        guard let id else { return nil }
        return allCategories().first { $0.id == id }
    }

    func account(id: UUID) -> LedgerAccount? {
        accounts(includeArchived: true).first { $0.id == id }
    }

    func groupMembers(of transaction: LedgerTransaction) -> [LedgerTransaction] {
        guard transaction.groupID != nil else { return [transaction] }
        let target: UUID? = transaction.groupID
        let descriptor = FetchDescriptor<LedgerTransaction>(
            predicate: #Predicate { $0.groupID == target && $0.deletedAt == nil }
        )
        return (try? context.fetch(descriptor)) ?? [transaction]
    }

    func netAssets() -> Int {
        accounts().filter(\.includeInTotal).map(\.balance).reduce(0, +)
    }

    // MARK: - 解析

    func parseContext() -> ParseContext {
        let categoryNames = Dictionary(allCategories().map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let rules = (try? context.fetch(FetchDescriptor<ParseRule>())) ?? []
        var learned: [String: String] = [:]
        for rule in rules {
            if let categoryID = rule.categoryID, let name = categoryNames[categoryID] {
                learned[rule.keyword] = name
            }
        }
        return ParseContext(
            today: today,
            calendar: calendar,
            accountNames: accounts().map(\.name),
            expenseCategories: categories(.expense).map(\.name),
            incomeCategories: categories(.income).map(\.name),
            tagNames: tags().map(\.name),
            learnedCategories: learned
        )
    }

    func makeDraft(from parsed: ParseDraft, source: TransactionSource) -> EditableDraft {
        let type: CategoryType = parsed.kind == .income ? .income : .expense
        let available = categories(type)
        let items = parsed.items.map { item in
            let categoryID = available.first { $0.name == item.categoryName }?.id ?? available.last?.id
            return EditableItem(
                name: item.name,
                amountText: item.amount.map(String.init) ?? "",
                quantity: item.quantity,
                categoryID: categoryID,
                isAllocated: item.isAllocated,
                suggestedCategoryID: categoryID
            )
        }
        let draft = EditableDraft(
            kind: parsed.kind,
            date: parsed.day.date(calendar: calendar),
            merchant: parsed.merchant ?? "",
            payment: paymentChoice(name: parsed.paymentName),
            transferTo: paymentChoice(name: parsed.transferToName),
            items: items,
            memo: parsed.memo,
            tagNames: parsed.tagNames,
            rawText: parsed.rawText,
            source: source
        )
        draft.sharedTotal = parsed.sharedTotal
        draft.sharedTotalCoversAll = parsed.sharedTotalCoversAll
        draft.originalItems = items
        // 沒講付款方式時預設「現金」（轉帳的轉出帳戶仍要使用者自己選）。
        // 帳本裡沒有現金帳戶（被刪或改名）就維持未選，不會偷偷新增帳戶。
        if parsed.kind != .transfer, draft.payment == .none, let cash = defaultCashAccount() {
            draft.payment = .existing(cash.id)
            draft.defaultedPayment = draft.payment
            draft.defaultedPaymentName = cash.name
        }
        draft.initialMerchant = draft.merchant
        draft.initialPayment = draft.payment
        return draft
    }

    /// 預設付款帳戶：任一語言的「現金」名稱優先（中文「現金」、英文「Cash」…），其次是類型為現金的帳戶。
    func defaultCashAccount() -> LedgerAccount? {
        let active = accounts().filter { !$0.archived }
        if let name = DefaultNames.existing(DefaultNames.cash, in: active.map(\.name)) {
            return active.first { $0.name == name }
        }
        return active.first { $0.kind == .cash }
    }

    /// 切換收入／支出後，用分類器重新建議分類。
    func reclassify(_ draft: EditableDraft) {
        let type: CategoryType = draft.kind == .income ? .income : .expense
        let available = categories(type)
        let classifier = CategoryClassifier(
            expenseCategories: categories(.expense).map(\.name),
            incomeCategories: categories(.income).map(\.name),
            learned: parseContext().learnedCategories
        )
        for index in draft.items.indices {
            let name = classifier.classify(itemName: draft.items[index].name, merchant: draft.merchant, kind: draft.kind)
            draft.items[index].categoryID = available.first { $0.name == name }?.id ?? available.last?.id
        }
    }

    private func paymentChoice(name: String?) -> PaymentChoice {
        guard let name, !name.isEmpty else { return .none }
        if let existing = accounts().first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return .existing(existing.id)
        }
        return .new(name)
    }

    // MARK: - 寫入

    /// 確認卡存入。回傳新建立的交易（給「復原」用）。
    @discardableResult
    func save(_ draft: EditableDraft) -> [LedgerTransaction] {
        guard draft.canSave, let account = resolve(draft.payment) else { return [] }
        let toAccount = draft.kind == .transfer ? resolve(draft.transferTo) : nil
        let tags = draft.tagNames.map(findOrCreateTag(named:))
        let included = draft.includedItems
        let groupID: UUID? = included.count > 1 ? draft.groupID : nil
        let dayKey = DayKey(draft.date, calendar: calendar).rawValue

        var created: [LedgerTransaction] = []
        for item in included {
            guard let amount = item.amount else { continue }
            let transaction = LedgerTransaction(kind: draft.kind, amount: amount, dayKey: dayKey, itemName: item.name)
            context.insert(transaction)
            transaction.quantity = item.quantity
            transaction.isAllocatedAmount = item.isAllocated
            transaction.merchant = draft.merchant.trimmingCharacters(in: .whitespaces)
            transaction.memo = draft.memo
            transaction.groupID = groupID
            transaction.sourceRaw = draft.source.rawValue
            transaction.rawText = draft.rawText
            transaction.account = account
            transaction.toAccount = toAccount
            transaction.category = draft.kind == .transfer ? nil : category(id: item.categoryID)
            transaction.tags = tags
            created.append(transaction)

            if let chosen = item.categoryID, chosen != item.suggestedCategoryID, !item.name.isEmpty {
                learn(keyword: item.name, categoryID: chosen)
            }
        }
        persist()
        onTransactionsCreated?(created.count)
        return created
    }

    struct TransactionFields {
        var kind: TransactionKind
        var amount: Int
        var quantity: Int
        var itemName: String
        var categoryID: UUID?
        var date: Date
        var accountID: UUID
        var toAccountID: UUID?
        var merchant: String
        var tagNames: [String]
        var memo: String
    }

    /// 手動表單：新增或更新一筆。`applyToGroup` 為 true 時，商家／日期／付款方式同步到整組。
    @discardableResult
    func upsert(_ existing: LedgerTransaction?, fields: TransactionFields, applyToGroup: Bool = false) -> LedgerTransaction {
        let dayKey = DayKey(fields.date, calendar: calendar).rawValue
        let transaction: LedgerTransaction
        if let existing {
            transaction = existing
            if transaction.amount != fields.amount { transaction.isAllocatedAmount = false }
            transaction.kind = fields.kind
            transaction.amount = fields.amount
            transaction.dayKey = dayKey
            transaction.itemName = fields.itemName
        } else {
            transaction = LedgerTransaction(kind: fields.kind, amount: fields.amount, dayKey: dayKey, itemName: fields.itemName)
            context.insert(transaction)
        }
        transaction.quantity = fields.quantity
        transaction.merchant = fields.merchant.trimmingCharacters(in: .whitespaces)
        transaction.memo = fields.memo
        transaction.category = fields.kind == .transfer ? nil : category(id: fields.categoryID)
        transaction.account = account(id: fields.accountID)
        transaction.toAccount = fields.kind == .transfer ? fields.toAccountID.flatMap(account(id:)) : nil
        transaction.tags = fields.tagNames.map(findOrCreateTag(named:))
        transaction.updatedAt = .now

        if applyToGroup, existing != nil {
            for member in groupMembers(of: transaction) where member.id != transaction.id {
                member.merchant = transaction.merchant
                member.dayKey = transaction.dayKey
                member.account = transaction.account
                member.updatedAt = .now
            }
        }
        persist()
        if existing == nil { onTransactionsCreated?(1) }
        return transaction
    }

    /// 把一筆從群組中拆出來。
    func ungroup(_ transaction: LedgerTransaction) {
        transaction.groupID = nil
        persist()
    }

    func softDelete(_ transactions: [LedgerTransaction]) {
        let now = Date()
        transactions.forEach { $0.deletedAt = now }
        persist()
    }

    func restore(_ transactions: [LedgerTransaction]) {
        transactions.forEach { $0.deletedAt = nil }
        persist()
    }

    func purge(_ transactions: [LedgerTransaction]) {
        transactions.forEach { context.delete($0) }
        persist()
    }

    func findOrCreateAccount(named name: String) -> LedgerAccount {
        if let existing = accounts(includeArchived: true).first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if existing.archived { existing.archived = false }
            return existing
        }
        let account = LedgerAccount(
            name: name,
            kind: AccountKind.guess(from: name),
            colorHex: Theme.palette.randomElement() ?? "#3B82F6",
            sortOrder: (accounts(includeArchived: true).map(\.sortOrder).max() ?? 0) + 1
        )
        account.isAutoCreated = true
        account.includeInTotal = false
        context.insert(account)
        return account
    }

    func findOrCreateTag(named name: String) -> LedgerTag {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let existing = tags().first(where: { $0.name == trimmed }) { return existing }
        let tag = LedgerTag(name: trimmed)
        context.insert(tag)
        return tag
    }

    func learn(keyword: String, categoryID: UUID) {
        let rules = (try? context.fetch(FetchDescriptor<ParseRule>())) ?? []
        if let rule = rules.first(where: { $0.keyword == keyword }) {
            rule.categoryID = categoryID
            rule.hitCount += 1
            rule.updatedAt = .now
        } else {
            let rule = ParseRule(keyword: keyword, categoryID: categoryID)
            rule.hitCount = 1
            context.insert(rule)
        }
    }

    /// 刪除分類：有紀錄的話要指定移轉目標（等同合併）。
    func deleteCategory(_ category: LedgerCategory, moveTo target: LedgerCategory?) {
        for transaction in category.transactions ?? [] {
            transaction.category = target
        }
        let categoryID: UUID? = category.id
        let descriptor = FetchDescriptor<LedgerBudget>(predicate: #Predicate { $0.categoryID == categoryID })
        let budgets = (try? context.fetch(descriptor)) ?? []
        budgets.forEach { context.delete($0) }
        context.delete(category)
        persist()
    }

    func setBudget(categoryID: UUID?, amount: Int?) {
        let all = (try? context.fetch(FetchDescriptor<LedgerBudget>())) ?? []
        let existing = all.first { $0.categoryID == categoryID }
        if let amount, amount > 0 {
            if let existing {
                existing.amount = amount
            } else {
                context.insert(LedgerBudget(categoryID: categoryID, amount: amount))
            }
        } else if let existing {
            context.delete(existing)
        }
        persist()
    }

    func persist() {
        do {
            try context.save()
        } catch {
            Telemetry.record(error, context: "persist")
            assertionFailure("儲存失敗：\(error)")
        }
    }

    private func resolve(_ choice: PaymentChoice) -> LedgerAccount? {
        switch choice {
        case .none: nil
        case .existing(let id): account(id: id)
        case .new(let name): findOrCreateAccount(named: name)
        }
    }
}
