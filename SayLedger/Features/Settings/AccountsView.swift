import SwiftData
import SwiftUI

struct AccountsView: View {
    @Environment(LedgerStore.self) var store
    @Query(sort: \LedgerAccount.sortOrder) var accounts: [LedgerAccount]
    @State var editing: LedgerAccount?
    @State var isAdding = false

    var body: some View {
        List {
            ForEach(accounts) { account in
                Button {
                    editing = account
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: account.kind.symbol)
                            .foregroundStyle(Color(hex: account.colorHex))
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name)
                            Text(subtitle(for: account)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        MoneyText(amount: account.balance)
                    }
                    .opacity(account.archived ? 0.5 : 1)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .onMove(perform: move)
        }
        .navigationTitle("帳戶／付款方式")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增", systemImage: "plus") { isAdding = true }
            }
        }
        .sheet(item: $editing) { account in
            AccountEditView(account: account)
        }
        .sheet(isPresented: $isAdding) {
            AccountEditView(account: nil)
        }
    }

    private func subtitle(for account: LedgerAccount) -> String {
        var parts = [account.kind.displayName]
        if !account.includeInTotal { parts.append(String(localized: "不計入淨資產", bundle: .l10n)) }
        if account.isAutoCreated { parts.append(String(localized: "語音自動新增", bundle: .l10n)) }
        if account.archived { parts.append(String(localized: "已封存", bundle: .l10n)) }
        return parts.joined(separator: "・")
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = accounts
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, account) in ordered.enumerated() { account.sortOrder = index }
        store.persist()
    }
}

struct AccountEditView: View {
    let account: LedgerAccount?
    @Environment(LedgerStore.self) var store
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var kind: AccountKind = .cash
    @State var colorHex = Theme.palette[6]
    @State var initialBalanceText = "0"
    @State var includeInTotal = true
    @State var archived = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名稱", text: $name)
                    Picker("類型", selection: $kind) {
                        ForEach(AccountKind.allCases) { Label($0.displayName, systemImage: $0.symbol).tag($0) }
                    }
                    TextField("初始餘額", text: $initialBalanceText)
                        .keyboardType(.numbersAndPunctuation)
                }
                Section {
                    ColorPalettePicker(selection: $colorHex)
                }
                Section {
                    Toggle("計入淨資產", isOn: $includeInTotal)
                    Toggle("封存（不出現在付款方式選單）", isOn: $archived)
                } footer: {
                    Text("餘額 = 初始餘額 + 收入 − 支出 + 轉入 − 轉出")
                }
            }
            .navigationTitle(account == nil ? "新增帳戶" : "編輯帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let account else { return }
        name = account.name
        kind = account.kind
        colorHex = account.colorHex
        initialBalanceText = String(account.initialBalance)
        includeInTotal = account.includeInTotal
        archived = account.archived
    }

    private func save() {
        let target: LedgerAccount
        if let account {
            target = account
        } else {
            let nextOrder = (store.accounts(includeArchived: true).map(\.sortOrder).max() ?? 0) + 1
            target = LedgerAccount(name: name, kind: kind, sortOrder: nextOrder)
            store.context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.kind = kind
        target.colorHex = colorHex
        target.initialBalance = Int(initialBalanceText) ?? 0
        target.includeInTotal = includeInTotal
        target.archived = archived
        store.persist()
        dismiss()
    }
}

struct ColorPalettePicker: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
            ForEach(Theme.palette, id: \.self) { hex in
                Button {
                    selection = hex
                } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 32, height: 32)
                        .overlay {
                            if selection == hex {
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("顏色 \(hex)")
                .accessibilityAddTraits(selection == hex ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
