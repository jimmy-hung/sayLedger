import SayLedgerCore
import SwiftData
import SwiftUI

/// 確認卡。付款方式未選、品項缺金額時紅框提示，補齊前不能存。
struct DraftReviewView: View {
    @Bindable var draft: EditableDraft
    let model: CaptureViewModel
    let onSave: () -> Void

    @Query(sort: \LedgerAccount.sortOrder) var allAccounts: [LedgerAccount]
    @Query(sort: \LedgerCategory.sortOrder) var allCategories: [LedgerCategory]

    private var accounts: [LedgerAccount] { allAccounts.filter { !$0.archived } }

    private var categories: [LedgerCategory] {
        let type: CategoryType = draft.kind == .income ? .income : .expense
        return allCategories.filter { $0.type == type && !$0.archived }
    }

    var body: some View {
        Form {
            if let notice = model.notice {
                Section {
                    Label(notice, systemImage: "info.circle").foregroundStyle(Theme.warning)
                }
            }

            Section {
                Picker("類型", selection: $draft.kind) {
                    ForEach(TransactionKind.allCases, id: \.self) { kind in
                        Text(kind.localizedName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: draft.kind) { model.reclassify(draft) }
            } footer: {
                if !draft.rawText.isEmpty {
                    Text("原句：\(draft.rawText)")
                }
            }

            paymentSection

            Section {
                if draft.kind != .transfer {
                    TextField("商家（選填）", text: $draft.merchant)
                }
                DatePicker("日期", selection: $draft.date, in: ...Date.now.addingTimeInterval(86_400 * 366), displayedComponents: .date)
            }

            Section {
                ForEach($draft.items) { $item in
                    DraftItemRow(item: $item, categories: categories, showsCategory: draft.kind != .transfer)
                }
                .onDelete { draft.items.remove(atOffsets: $0) }
                if draft.kind != .transfer {
                    Button("新增品項", systemImage: "plus") {
                        Telemetry.tap("add_item", screen: "capture_review")
                        model.addEmptyItem(to: draft)
                    }
                }
            } header: {
                Text(draft.kind == .transfer ? "金額" : "品項")
            } footer: {
                if draft.includedItems.count > 1 {
                    Text("合計 \(Formatters.money(draft.total))・商家、日期、付款方式套用整組")
                }
            }

            Section("備註") {
                TextField("選填", text: $draft.memo, axis: .vertical)
            }

            Section {
                Button(action: onSave) {
                    Text(saveTitle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!draft.canSave)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                if let message = draft.validationMessage {
                    HStack(spacing: 8) {
                        MascotView(mood: .confused, size: 36)
                        Text(message).foregroundStyle(Theme.expense)
                    }
                }
            }

            Section {
                if draft.offersCombo {
                    Button("重新選擇組合", systemImage: "square.stack.3d.up") {
                        Telemetry.tap("edit_combo", screen: "capture_review")
                        model.editCombo(draft)
                    }
                }
                Button("回去修改原句", systemImage: "arrow.uturn.backward") {
                    Telemetry.tap("back_to_input", screen: "capture_review")
                    model.backToInput()
                }
            }
        }
    }

    private var saveTitle: String {
        let count = draft.includedItems.count
        return count > 1 ? String(localized: "存入 \(count) 筆", bundle: .l10n) : String(localized: "存入", bundle: .l10n)
    }

    @ViewBuilder
    private var paymentSection: some View {
        Section {
            PaymentPicker(
                title: draft.kind == .transfer ? String(localized: "轉出帳戶", bundle: .l10n) : String(localized: "付款方式", bundle: .l10n),
                selection: $draft.payment,
                accounts: accounts
            )
            if draft.kind == .transfer {
                PaymentPicker(title: String(localized: "轉入帳戶", bundle: .l10n), selection: $draft.transferTo, accounts: accounts)
            }
        } footer: {
            PaymentHint(draft: draft)
        }
        .listRowBackground(draft.isPaymentMissing ? Theme.expense.opacity(0.12) : nil)
    }
}

/// 付款方式選單：未選、既有帳戶、或存入時要新增的新名稱。
struct PaymentPicker: View {
    let title: String
    @Binding var selection: PaymentChoice
    let accounts: [LedgerAccount]

    var body: some View {
        Picker(title, selection: $selection) {
            Text("請選擇").tag(PaymentChoice.none)
            ForEach(accounts) { account in
                Text(account.name).tag(PaymentChoice.existing(account.id))
            }
            if case .new(let name) = selection {
                Text("\(name)（新增）").tag(PaymentChoice.new(name))
            }
        }
    }
}

/// 付款方式下方的提示：未選（紅字）、用預設現金、或會新增帳戶。
struct PaymentHint: View {
    let draft: EditableDraft

    var body: some View {
        if draft.isPaymentMissing {
            Text("這句沒有提到付款方式，請選一個。")
                .foregroundStyle(Theme.expense)
        } else if draft.isUsingDefaultPayment {
            Text("沒有提到付款方式，已預設為「\(draft.defaultedPaymentName ?? "")」，可點選更改。")
                .foregroundStyle(Theme.warning)
        } else if case .new(let name) = draft.payment {
            Text("「\(name)」還不在帳戶清單，存入時會自動新增（不計入淨資產，可到「我的 → 帳戶」調整）。")
        }
    }
}

/// 確認卡中的單一品項。
struct DraftItemRow: View {
    @Binding var item: EditableItem
    let categories: [LedgerCategory]
    let showsCategory: Bool

    private var isMissingAmount: Bool { item.isIncluded && item.amount == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    item.isIncluded.toggle()
                } label: {
                    Image(systemName: item.isIncluded ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isIncluded ? Theme.primary : .secondary)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.isIncluded ? "取消勾選" : "勾選")

                TextField("品名", text: $item.name)

                TextField("金額", text: $item.amountText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 96, height: 36)
                    .padding(.horizontal, 6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(isMissingAmount ? Theme.expense : Color.secondary.opacity(0.3),
                                          lineWidth: isMissingAmount ? 2 : 1)
                    }
                    .onChange(of: item.amountText) { item.isAllocated = false }
            }

            HStack(spacing: 12) {
                if showsCategory {
                    Picker("分類", selection: $item.categoryID) {
                        ForEach(categories) { category in
                            Text(category.label).tag(Optional(category.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Spacer()
                if showsCategory {
                    Stepper("數量 \(item.quantity)", value: $item.quantity, in: 1...99)
                        .font(.subheadline)
                        .fixedSize()
                }
            }

            if isMissingAmount {
                Text("請輸入金額").font(.caption).foregroundStyle(Theme.expense)
            } else if item.isAllocated {
                Text("分配金額，可修改").font(.caption).foregroundStyle(Theme.warning)
            }
        }
        .opacity(item.isIncluded ? 1 : 0.5)
    }
}
