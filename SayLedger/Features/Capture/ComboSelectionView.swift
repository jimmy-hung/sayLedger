import SayLedgerCore
import SwiftUI

/// 句子有「共 X 元」時：勾選哪些品項算在這個總額裡，合併成一筆；沒勾的品項各自計算金額。
struct ComboSelectionView: View {
    let draft: EditableDraft
    let model: CaptureViewModel

    @State var selected: Set<UUID> = []
    @State var amountText = ""

    private var amount: Int? {
        guard let value = Int(amountText), value > 0 else { return nil }
        return value
    }

    private var pickedNames: [String] {
        draft.originalItems.filter { selected.contains($0.id) }.map { $0.name.isEmpty ? String(localized: "未命名", bundle: .l10n) : $0.name }
    }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    MascotView(mood: .organizing, size: 52)
                    Text("你提到「共 \(Formatters.money(draft.sharedTotal ?? 0))」。勾選要算在這個金額裡的品項，會合併成一筆；沒勾的品項各自計算。")
                        .font(.subheadline)
                }
            }

            Section("品項") {
                ForEach(draft.originalItems) { item in
                    Button {
                        toggle(item.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selected.contains(item.id) ? Theme.primary : .secondary)
                            Text(item.name.isEmpty ? String(localized: "未命名", bundle: .l10n) : item.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            if !item.isAllocated, let price = item.amount {
                                Text("已講價格 \(Formatters.money(price))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityAddTraits(selected.contains(item.id) ? .isSelected : [])
                }
            }

            Section {
                HStack {
                    Text("組合金額")
                    Spacer()
                    Text("$").foregroundStyle(.secondary)
                    TextField("0", text: $amountText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 100)
                }
            } footer: {
                Text(previewText)
            }

            Section {
                Button {
                    if let amount { model.applyCombo(selected: selected, amount: amount) }
                } label: {
                    Text(selected.count > 1 ? "合併成一筆" : "下一步")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || amount == nil)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                Button("不組合，各品項平均分配金額", systemImage: "square.split.2x1") { model.skipCombo() }
                Button("回去修改原句", systemImage: "arrow.uturn.backward") { model.backToInput() }
            }
        }
        .onAppear(perform: selectDefaults)
        .onChange(of: selected) { refreshAmount() }
    }

    private var previewText: String {
        guard !selected.isEmpty else { return String(localized: "至少勾選一個品項。", bundle: .l10n) }
        let combo = pickedNames.joined(separator: "＋")
        let others = draft.originalItems.count - selected.count
        let otherText = others > 0 ? String(localized: "；其餘 \(others) 項各自計算（沒講價格的要自己填）", bundle: .l10n) : ""
        let price = amount.map { Formatters.money($0) } ?? "$ ?"
        return String(localized: "將存成「\(combo)」\(price)\(otherText)。", bundle: .l10n)
    }

    /// 預設勾選：沒有講價格、由總額分配的品項；都沒有就全選。
    private func selectDefaults() {
        guard selected.isEmpty else { return }
        let allocated = draft.originalItems.filter(\.isAllocated).map(\.id)
        selected = Set(allocated.isEmpty ? draft.originalItems.map(\.id) : allocated)
        refreshAmount()
    }

    private func toggle(_ id: UUID) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    private func refreshAmount() {
        guard !selected.isEmpty else { return }
        amountText = String(draft.suggestedComboAmount(selected: selected))
    }
}
