import CloudKit
import SayLedgerCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 標籤

struct TagsView: View {
    @Environment(LedgerStore.self) var store
    @Query(sort: \LedgerTag.name) var tags: [LedgerTag]
    @State var renaming: LedgerTag?
    @State var newName = ""

    var body: some View {
        List {
            ForEach(tags) { tag in
                Button {
                    newName = tag.name
                    renaming = tag
                } label: {
                    HStack {
                        Text("#\(tag.name)")
                        Spacer()
                        Text("\((tag.transactions ?? []).filter { $0.deletedAt == nil }.count) 筆")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                offsets.map { tags[$0] }.forEach { store.context.delete($0) }
                store.persist()
            }
        }
        .overlay {
            if tags.isEmpty {
                EmptyHint(symbol: "number", title: String(localized: "還沒有標籤", bundle: .l10n),
                          message: String(localized: "在手動表單輸入標籤後會出現在這裡。", bundle: .l10n))
            }
        }
        .navigationTitle("標籤")
        .alert("重新命名", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名稱", text: $newName)
            Button("取消", role: .cancel) { renaming = nil }
            Button("儲存") { rename() }
        } message: {
            Text("如果和既有標籤同名，會合併成一個。")
        }
    }

    private func rename() {
        guard let tag = renaming else { return }
        let name = newName.trimmingCharacters(in: .whitespaces)
        renaming = nil
        guard !name.isEmpty, name != tag.name else { return }
        if let existing = tags.first(where: { $0.name == name && $0.id != tag.id }) {
            // 合併：把紀錄搬到既有標籤
            for transaction in tag.transactions ?? [] {
                var list = transaction.tagList.filter { $0.id != tag.id }
                if !list.contains(where: { $0.id == existing.id }) { list.append(existing) }
                transaction.tags = list
            }
            store.context.delete(tag)
        } else {
            tag.name = name
        }
        store.persist()
    }
}

// MARK: - 預算

struct BudgetView: View {
    @Environment(LedgerStore.self) var store
    @Query var budgets: [LedgerBudget]
    @Query(sort: \LedgerCategory.sortOrder) var categories: [LedgerCategory]
    /// 目前正在編輯的列（nil = 沒有）。數字鍵盤沒有 return 鍵，靠鍵盤上的「完成」或捲動收起。
    @FocusState var focusedRow: String?

    private var expenseCategories: [LedgerCategory] { categories.filter { $0.type == .expense && !$0.archived } }

    var body: some View {
        Form {
            Section {
                budgetField(String(localized: "每月總預算", bundle: .l10n), categoryID: nil)
            } footer: {
                Text("達 80% 首頁會變橘色提醒，超過 100% 變紅色。每月沿用同一金額。")
            }
            Section("分類預算（選填）") {
                ForEach(expenseCategories) { category in
                    budgetField(category.label, categoryID: category.id)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { focusedRow = nil }
            }
        }
        .navigationTitle("預算")
    }

    private func budgetField(_ title: String, categoryID: UUID?) -> some View {
        let current = budgets.first { $0.categoryID == categoryID }?.amount
        return BudgetRow(title: title, rowID: categoryID?.uuidString ?? "total", initial: current,
                         focusedRow: $focusedRow) { value in
            store.setBudget(categoryID: categoryID, amount: value)
        }
    }
}

private struct BudgetRow: View {
    let title: String
    let rowID: String
    let initial: Int?
    var focusedRow: FocusState<String?>.Binding
    let onCommit: (Int?) -> Void
    @State var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("未設定", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 120)
                .focused(focusedRow, equals: rowID)
                // 每次輸入就存：不依賴「結束編輯」，直接返回上一頁也不會遺失
                .onChange(of: text) { _, newValue in
                    let digits = newValue.filter(\.isNumber)
                    if digits != newValue { text = digits; return }
                    onCommit(Int(digits))
                }
        }
        .onAppear { text = initial.map(String.init) ?? "" }
    }
}

// MARK: - 回收桶

struct TrashView: View {
    @Environment(LedgerStore.self) var store
    @Query(filter: #Predicate<LedgerTransaction> { $0.deletedAt != nil },
           sort: [SortDescriptor(\LedgerTransaction.deletedAt, order: .reverse)])
    private var deleted: [LedgerTransaction]
    @State var confirmEmpty = false

    var body: some View {
        List {
            ForEach(deleted) { transaction in
                TransactionRow(transaction: transaction, showsDate: true)
                    .swipeActions(edge: .leading) {
                        Button("還原", systemImage: "arrow.uturn.backward") { store.restore([transaction]) }
                            .tint(Theme.income)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("永久刪除", systemImage: "trash", role: .destructive) { store.purge([transaction]) }
                    }
            }
        }
        .overlay {
            if deleted.isEmpty {
                EmptyHint(symbol: "trash", title: String(localized: "回收桶是空的", bundle: .l10n),
                          message: String(localized: "刪除的紀錄會先放在這裡，可以還原。", bundle: .l10n))
            }
        }
        .navigationTitle("回收桶")
        .toolbar {
            if !deleted.isEmpty {
                Button("清空", role: .destructive) { confirmEmpty = true }
            }
        }
        .confirmationDialog("永久刪除回收桶內 \(deleted.count) 筆紀錄？", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("永久刪除", role: .destructive) { store.purge(deleted) }
        } message: {
            Text("這個動作無法復原。")
        }
    }
}

// MARK: - 匯出／備份／還原

struct DataManagementView: View {
    @Environment(LedgerStore.self) var store
    @Environment(ToastCenter.self) var toast
    @State var exportedURL: URL?
    @State var errorMessage: String?
    @State var isImporting = false
    @State var pendingRestore: Data?
    @State var cloudStatus: CKAccountStatus?

    var body: some View {
        Form {
            Section {
                Label(cloudStatusText, systemImage: cloudStatusIcon)
            } header: {
                Text("iCloud 同步")
            } footer: {
                Text("資料存在你自己的 iCloud，開發者看不到。")
            }

            Section {
                Button("匯出 CSV（逐筆明細）", systemImage: "tablecells") { export(csv: true) }
                Button("匯出 JSON 完整備份", systemImage: "doc.badge.arrow.up") { export(csv: false) }
                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Label("分享 \(exportedURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("匯出")
            } footer: {
                Text("JSON 備份包含帳戶、分類、標籤、預算、學習偏好與所有紀錄，可用來還原。")
            }

            Section {
                Button("從 JSON 備份還原…", systemImage: "arrow.down.doc") { isImporting = true }
            } header: {
                Text("還原")
            } footer: {
                Text("還原會覆蓋目前所有資料，建議先匯出一份備份。")
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(Theme.expense) }
            }
        }
        .navigationTitle("匯出／備份／還原")
        .task { cloudStatus = await CloudSync.accountStatus() }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                do {
                    pendingRestore = try Data(contentsOf: url)
                } catch {
                    Telemetry.record(error, context: "read_backup_file")
                    errorMessage = String(localized: "讀取檔案失敗：\(error.localizedDescription)", bundle: .l10n)
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog("用這份備份覆蓋目前所有資料？",
                            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button("覆蓋並還原", role: .destructive) { restore() }
        } message: {
            Text("目前的資料會被取代，無法復原。")
        }
    }

    private var cloudStatusText: String {
        guard CloudSync.isEnabled else {
            return String(localized: "iCloud 無法使用，資料只存在這台裝置。", bundle: .l10n)
        }
        switch cloudStatus {
        case nil: return String(localized: "檢查中…", bundle: .l10n)
        case .available: return String(localized: "已開啟，資料會自動同步到你的 iCloud。", bundle: .l10n)
        case .noAccount:
            return String(localized: "未登入 iCloud，資料只存在這台裝置。登入後會自動開始同步。", bundle: .l10n)
        default: return String(localized: "iCloud 無法使用，資料只存在這台裝置。", bundle: .l10n)
        }
    }

    private var cloudStatusIcon: String {
        CloudSync.isEnabled && cloudStatus == .available ? "checkmark.icloud" : "xmark.icloud"
    }

    private func export(csv: Bool) {
        do {
            exportedURL = try Telemetry.measure(csv ? "export_csv" : "export_json") { _ in
                csv ? try BackupService.exportCSV(store.context) : try BackupService.exportJSON(store.context)
            }
            Telemetry.log(.exportData(format: csv ? "csv" : "json"))
            errorMessage = nil
        } catch {
            Telemetry.record(error, context: csv ? "export_csv" : "export_json")
            errorMessage = String(localized: "匯出失敗：\(error.localizedDescription)", bundle: .l10n)
        }
    }

    private func restore() {
        guard let data = pendingRestore else { return }
        pendingRestore = nil
        do {
            let count = try Telemetry.measure("restore_backup") { trace in
                let count = try BackupService.restore(from: data, into: store.context)
                trace.set("records", count)
                return count
            }
            Telemetry.log(.restoreBackup(success: true, count: count))
            toast.show(String(localized: "已還原 \(count) 筆紀錄", bundle: .l10n))
            errorMessage = nil
        } catch {
            Telemetry.log(.restoreBackup(success: false, count: 0))
            Telemetry.record(error, context: "restore_backup")
            errorMessage = String(localized: "還原失敗：\(error.localizedDescription)", bundle: .l10n)
        }
    }
}
