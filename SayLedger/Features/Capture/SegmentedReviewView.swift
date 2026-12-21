import SayLedgerCore
import SwiftData
import SwiftUI

/// 分段確認卡：一句話提到多個地點時，每個地點一段，各自有商家、付款方式與品項。
/// 收入／支出與日期整句共用；存入時每個地點各自一組。
struct SegmentedReviewView: View {
    let drafts: [EditableDraft]
    let model: CaptureViewModel
    let onSave: () -> Void

    @Query(sort: \LedgerAccount.sortOrder) var allAccounts: [LedgerAccount]
    @Query(sort: \LedgerCategory.sortOrder) var allCategories: [LedgerCategory]

    @State private var kind: TransactionKind
    @State private var date: Date

    init(drafts: [EditableDraft], model: CaptureViewModel, onSave: @escaping () -> Void) {
        self.drafts = drafts
        self.model = model
        self.onSave = onSave
        _kind = State(initialValue: drafts.first?.kind ?? .expense)
        _date = State(initialValue: drafts.first?.date ?? .now)
    }

    private var accounts: [LedgerAccount] { allAccounts.filter { !$0.archived } }

    private var categories: [LedgerCategory] {
        let type: CategoryType = kind == .income ? .income : .expense
        return allCategories.filter { $0.type == type && !$0.archived }
    }

    private var total: Int { drafts.map(\.total).reduce(0, +) }
    private var itemCount: Int { drafts.map(\.includedItems.count).reduce(0, +) }

    /// 第一個還沒填好的段落的提示，前面加上第幾站。
    private var validationMessage: String? {
        for (index, draft) in drafts.enumerated() {
            if let message = draft.validationMessage { return String(localized: "第 \(index + 1) 站：\(message)", bundle: .l10n) }
        }
        return nil
    }

    var body: some View {
        Form {
            if let notice = model.notice {
                Section {
                    Label(notice, systemImage: "info.circle").foregroundStyle(Theme.warning)
                }
            }

            Section {
                // 多地點只會是收支，轉帳不分段
                Picker("類型", selection: $kind) {
                    Text(TransactionKind.expense.localizedName).tag(TransactionKind.expense)
                    Text(TransactionKind.income.localizedName).tag(TransactionKind.income)
                }
                .pickerStyle(.segmented)
                .onChange(of: kind) {
                    for draft in drafts {
                        draft.kind = kind
                        model.reclassify(draft)
                    }
                }
            } footer: {
                if let raw = drafts.first?.rawText, !raw.isEmpty {
                    Text("原句：\(raw)")
                }
            }

            Section {
                DatePicker("日期", selection: $date, in: ...Date.now.addingTimeInterval(86_400 * 366), displayedComponents: .date)
                    .onChange(of: date) {
                        for draft in drafts { draft.date = date }
                    }
            } footer: {
                Text("偵測到 \(drafts.count) 個地點，每個地點各自存成一組，日期套用全部。")
            }

            ForEach(Array(drafts.enumerated()), id: \.element.groupID) { index, draft in
                SegmentSection(draft: draft, index: index, accounts: accounts, categories: categories, model: model)
            }

            Section {
                Button(action: onSave) {
                    Text("存入 \(itemCount) 筆・\(Formatters.money(total))")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canSaveAll)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                if let message = validationMessage {
                    HStack(spacing: 8) {
                        MascotView(mood: .confused, size: 36)
                        Text(message).foregroundStyle(Theme.expense)
                    }
                }
            }

            Section {
                Button("回去修改原句", systemImage: "arrow.uturn.backward") {
                    Telemetry.tap("back_to_input", screen: "capture_review_segmented")
                    model.backToInput()
                }
            }
        }
    }
}

/// 分段確認卡中的一個地點。
private struct SegmentSection: View {
    @Bindable var draft: EditableDraft
    let index: Int
    let accounts: [LedgerAccount]
    let categories: [LedgerCategory]
    let model: CaptureViewModel

    var body: some View {
        Section {
            TextField("商家（選填）", text: $draft.merchant)
            PaymentPicker(title: String(localized: "付款方式", bundle: .l10n), selection: $draft.payment, accounts: accounts)
                .listRowBackground(draft.isPaymentMissing ? Theme.expense.opacity(0.12) : nil)
            ForEach($draft.items) { $item in
                DraftItemRow(item: $item, categories: categories, showsCategory: true)
            }
            .onDelete { draft.items.remove(atOffsets: $0) }
            Button("新增品項", systemImage: "plus") {
                Telemetry.tap("add_item", screen: "capture_review_segmented")
                model.addEmptyItem(to: draft)
            }
            if draft.offersCombo {
                Button("重新選擇組合", systemImage: "square.stack.3d.up") {
                    Telemetry.tap("edit_combo", screen: "capture_review_segmented")
                    model.editCombo(draft)
                }
            }
            TextField("備註（選填）", text: $draft.memo, axis: .vertical)
        } header: {
            Text("第 \(index + 1) 站・\(draft.merchant.isEmpty ? "未填商家" : draft.merchant)")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                PaymentHint(draft: draft)
                Text("小計 \(Formatters.money(draft.total))")
            }
        }
    }
}
