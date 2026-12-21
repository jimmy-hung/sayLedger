import SayLedgerCore
import SwiftData
import SwiftUI

/// 手動表單：新增或編輯一筆。
struct TransactionFormView: View {
    enum Mode {
        case create
        case edit(LedgerTransaction)

        var transaction: LedgerTransaction? {
            if case .edit(let transaction) = self { return transaction }
            return nil
        }
    }

    let mode: Mode
    var onFinish: (() -> Void)?

    @Environment(LedgerStore.self) var store
    @Environment(ToastCenter.self) var toast
    @Environment(\.dismiss) var dismiss

    @Query(sort: \LedgerAccount.sortOrder) var allAccounts: [LedgerAccount]
    @Query(sort: \LedgerCategory.sortOrder) var allCategories: [LedgerCategory]

    @State var kind: TransactionKind = .expense
    @State var amountText = ""
    @State var quantity = 1
    @State var itemName = ""
    @State var categoryID: UUID?
    @State var date = Date()
    @State var accountID: UUID?
    @State var toAccountID: UUID?
    @State var merchant = ""
    @State var tagsText = ""
    @State var memo = ""
    @State var applyToGroup = true
    @State var showsValidation = false
    @State var confirmDelete = false
    @State var didLoad = false
    @FocusState var amountFocused: Bool

    init(mode: Mode, onFinish: (() -> Void)? = nil) {
        self.mode = mode
        self.onFinish = onFinish
    }

    private var accounts: [LedgerAccount] { allAccounts.filter { !$0.archived || $0.id == accountID || $0.id == toAccountID } }

    private var categories: [LedgerCategory] {
        let type: CategoryType = kind == .income ? .income : .expense
        return allCategories.filter { $0.type == type && (!$0.archived || $0.id == categoryID) }
    }

    private var amount: Int? {
        guard let value = Int(amountText), value > 0 else { return nil }
        return value
    }

    private var tagNames: [String] {
        let separators = CharacterSet(charactersIn: ",，、 ")
        var seen = Set<String>()
        return tagsText.components(separatedBy: separators)
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(20)) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .prefix(10)
            .map { $0 }
    }

    private var errors: [String: String] {
        var result: [String: String] = [:]
        if amount == nil { result["amount"] = String(localized: "請輸入大於 0 的金額", bundle: .l10n) }
        if accountID == nil {
            result["account"] = kind == .transfer
                ? String(localized: "請選擇轉出帳戶", bundle: .l10n) : String(localized: "請選擇付款方式", bundle: .l10n)
        }
        if kind == .transfer {
            if toAccountID == nil { result["toAccount"] = String(localized: "請選擇轉入帳戶", bundle: .l10n) }
            if toAccountID != nil, toAccountID == accountID { result["toAccount"] = String(localized: "轉出與轉入不能相同", bundle: .l10n) }
        }
        return result
    }

    private var isEditingGroupMember: Bool { mode.transaction?.groupID != nil }

    var body: some View {
        Form {
            Section {
                Picker("類型", selection: $kind) {
                    ForEach(TransactionKind.allCases, id: \.self) { Text($0.localizedName).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: kind) {
                    if !categories.contains(where: { $0.id == categoryID }) { categoryID = categories.first?.id }
                }

                HStack {
                    Text("$").font(.title.bold()).foregroundStyle(.secondary)
                    TextField("0", text: $amountText)
                        .font(.system(size: 40, weight: .semibold))
                        .keyboardType(.numberPad)
                        .monospacedDigit()
                        .focused($amountFocused)
                }
                fieldError("amount")
            }

            if kind != .transfer {
                Section("分類") {
                    categoryGrid
                }
            }

            Section {
                if kind != .transfer {
                    TextField("項目（例如：牛肉麵）", text: $itemName)
                    Stepper("數量 \(quantity)", value: $quantity, in: 1...99)
                }
                DatePicker("日期", selection: $date, displayedComponents: .date)
                Picker(kind == .transfer ? "轉出帳戶" : "付款方式", selection: $accountID) {
                    Text("請選擇").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                fieldError("account")
                if kind == .transfer {
                    Picker("轉入帳戶", selection: $toAccountID) {
                        Text("請選擇").tag(UUID?.none)
                        ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                    fieldError("toAccount")
                }
            }

            Section {
                if kind != .transfer {
                    TextField("商家", text: $merchant)
                }
                TextField("標籤（用逗號分隔，最多 10 個）", text: $tagsText)
                TextField("備註", text: $memo, axis: .vertical)
                    .onChange(of: memo) { if memo.count > 200 { memo = String(memo.prefix(200)) } }
            }

            if isEditingGroupMember {
                Section {
                    Toggle("商家、日期、付款方式套用到整組", isOn: $applyToGroup)
                    if let transaction = mode.transaction {
                        Button("從群組拆出來") {
                            store.ungroup(transaction)
                            finish()
                        }
                    }
                }
            }

            Section {
                Button {
                    save(andContinue: false)
                } label: {
                    Text("儲存").frame(maxWidth: .infinity, minHeight: 44).font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if mode.transaction == nil {
                    Button("儲存並再記一筆") { save(andContinue: true) }
                        .frame(maxWidth: .infinity)
                } else {
                    Button("複製這筆") { duplicate() }
                        .frame(maxWidth: .infinity)
                }
            }

            if mode.transaction != nil {
                Section {
                    Button("刪除", role: .destructive) { confirmDelete = true }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(mode.transaction == nil ? "手動記帳" : "編輯紀錄")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("刪除這筆紀錄？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("移到回收桶", role: .destructive) { delete() }
        } message: {
            Text("可以在「我的 → 回收桶」還原。")
        }
        .onAppear(perform: load)
    }

    // MARK: - 分類格狀選單

    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(categories) { category in
                Button {
                    categoryID = category.id
                } label: {
                    VStack(spacing: 4) {
                        CategoryBadge(icon: category.icon, colorHex: category.colorHex, size: 40)
                        Text(category.name).font(.caption).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(categoryID == category.id ? Theme.primary : .clear, lineWidth: 2)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(categoryID == category.id ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func fieldError(_ key: String) -> some View {
        if showsValidation, let message = errors[key] {
            Text(message).font(.caption).foregroundStyle(Theme.expense)
        }
    }

    // MARK: - 動作

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let transaction = mode.transaction {
            kind = transaction.kind
            amountText = String(transaction.amount)
            quantity = transaction.quantity
            itemName = transaction.itemName
            categoryID = transaction.category?.id
            date = transaction.day.date(calendar: store.calendar)
            accountID = transaction.account?.id
            toAccountID = transaction.toAccount?.id
            merchant = transaction.merchant
            tagsText = transaction.tagList.map(\.name).joined(separator: ", ")
            memo = transaction.memo
        } else {
            categoryID = categories.first?.id
            amountFocused = true
        }
    }

    private func makeFields() -> LedgerStore.TransactionFields? {
        guard errors.isEmpty, let amount, let accountID else { return nil }
        return LedgerStore.TransactionFields(
            kind: kind, amount: amount, quantity: kind == .transfer ? 1 : quantity,
            itemName: kind == .transfer ? "" : itemName.trimmingCharacters(in: .whitespaces),
            categoryID: categoryID, date: date, accountID: accountID,
            toAccountID: kind == .transfer ? toAccountID : nil,
            merchant: kind == .transfer ? "" : merchant, tagNames: tagNames, memo: memo
        )
    }

    private func save(andContinue: Bool) {
        guard let fields = makeFields() else {
            showsValidation = true
            return
        }
        let saved = store.upsert(mode.transaction, fields: fields, applyToGroup: isEditingGroupMember && applyToGroup)
        if mode.transaction == nil {
            let message = String(localized: "已存入「\(saved.displayName)」\(Formatters.money(saved.amount))", bundle: .l10n)
            toast.show(message, actionTitle: String(localized: "復原", bundle: .l10n)) { [store] in
                store.softDelete([saved])
            }
        }
        if andContinue {
            amountText = ""
            itemName = ""
            merchant = ""
            memo = ""
            quantity = 1
            showsValidation = false
            amountFocused = true
        } else {
            finish()
        }
    }

    private func duplicate() {
        guard let fields = makeFields() else {
            showsValidation = true
            return
        }
        let copy = store.upsert(nil, fields: fields)
        toast.show(String(localized: "已複製「\(copy.displayName)」", bundle: .l10n))
        finish()
    }

    private func delete() {
        guard let transaction = mode.transaction else { return }
        store.softDelete([transaction])
        toast.show(String(localized: "已移到回收桶", bundle: .l10n), actionTitle: String(localized: "復原", bundle: .l10n)) { [store] in
            store.restore([transaction])
        }
        finish()
    }

    private func finish() {
        if let onFinish {
            onFinish()
        } else {
            dismiss()
        }
    }
}
