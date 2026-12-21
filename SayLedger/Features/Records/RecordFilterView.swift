import SayLedgerCore
import SwiftData
import SwiftUI

struct RecordFilterView: View {
    @Binding var filter: RecordFilter
    @Environment(\.dismiss) var dismiss
    @Query(sort: \LedgerCategory.sortOrder) var categories: [LedgerCategory]
    @Query(sort: \LedgerAccount.sortOrder) var accounts: [LedgerAccount]
    @State var minText = ""
    @State var maxText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("期間") {
                    Picker("期間", selection: $filter.period) {
                        ForEach(RecordFilter.Period.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("類型") {
                    ForEach(TransactionKind.allCases, id: \.self) { kind in
                        toggleRow(kind.localizedName, isOn: filter.kinds.contains(kind)) {
                            filter.kinds.formSymmetricDifference([kind])
                        }
                    }
                }

                Section("分類") {
                    ForEach(categories) { category in
                        toggleRow(category.label, isOn: filter.categoryIDs.contains(category.id)) {
                            filter.categoryIDs.formSymmetricDifference([category.id])
                        }
                    }
                }

                Section("帳戶") {
                    ForEach(accounts) { account in
                        toggleRow(account.name, isOn: filter.accountIDs.contains(account.id)) {
                            filter.accountIDs.formSymmetricDifference([account.id])
                        }
                    }
                }

                Section("金額區間") {
                    HStack {
                        TextField("最低", text: $minText).keyboardType(.numberPad)
                        Text("～")
                        TextField("最高", text: $maxText).keyboardType(.numberPad)
                    }
                    .onChange(of: minText) { filter.minAmount = Int(minText) }
                    .onChange(of: maxText) { filter.maxAmount = Int(maxText) }
                }
            }
            .navigationTitle("篩選")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清除") {
                        let period = filter.period
                        filter = RecordFilter()
                        filter.period = period
                        minText = ""
                        maxText = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                minText = filter.minAmount.map(String.init) ?? ""
                maxText = filter.maxAmount.map(String.init) ?? ""
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(Theme.primary) }
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
