import Foundation
import SayLedgerCore

/// 付款方式選擇：尚未選、既有帳戶、或存入時要自動新增的新名稱。
enum PaymentChoice: Hashable {
    case none
    case existing(UUID)
    case new(String)
}

struct EditableItem: Identifiable, Hashable {
    let id = UUID()
    var isIncluded = true
    var name: String
    var amountText: String
    var quantity: Int
    var categoryID: UUID?
    var isAllocated: Bool
    /// 解析建議的分類；使用者改掉時會學習偏好。
    let suggestedCategoryID: UUID?

    var amount: Int? {
        guard let value = Int(amountText.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
        return value
    }
}

/// 確認卡的可編輯草稿。解析結果永遠先進這裡，使用者確認才存入。
@Observable
final class EditableDraft {
    var kind: TransactionKind
    var date: Date
    var merchant: String
    var payment: PaymentChoice
    var transferTo: PaymentChoice
    var items: [EditableItem]
    var memo: String
    var tagNames: [String]
    let rawText: String
    let source: TransactionSource
    let groupID = UUID()
    /// 多個品項共用的總額（「共95」）；有值時先進「選擇組合」頁。
    var sharedTotal: Int?
    var sharedTotalCoversAll = false
    /// 解析出來的原始品項，「重新選擇組合」時用來還原。
    var originalItems: [EditableItem] = []
    /// 句子沒提到付款方式、由 App 帶入的預設值（現金）。使用者改掉後提示就消失。
    var defaultedPayment: PaymentChoice?
    /// 預設帶入的帳戶名稱（提示文字用）。
    var defaultedPaymentName: String?
    /// 進確認卡時的商家與付款方式，用來統計使用者是否手動修正（分析解析準確度）。
    var initialMerchant = ""
    var initialPayment: PaymentChoice = .none

    /// 使用者在確認卡改了幾個品項的分類。
    var categoryChanges: Int { includedItems.filter { $0.categoryID != $0.suggestedCategoryID }.count }
    var paymentChanged: Bool { payment != initialPayment }
    var merchantChanged: Bool { merchant.trimmingCharacters(in: .whitespaces) != initialMerchant }

    init(
        kind: TransactionKind,
        date: Date,
        merchant: String,
        payment: PaymentChoice,
        transferTo: PaymentChoice,
        items: [EditableItem],
        memo: String,
        tagNames: [String],
        rawText: String,
        source: TransactionSource
    ) {
        self.kind = kind
        self.date = date
        self.merchant = merchant
        self.payment = payment
        self.transferTo = transferTo
        self.items = items
        self.memo = memo
        self.tagNames = tagNames
        self.rawText = rawText
        self.source = source
    }

    var includedItems: [EditableItem] { items.filter(\.isIncluded) }

    var isPaymentMissing: Bool { payment == .none }

    /// 目前用的是預設付款方式（句子沒講），確認卡要提示「已預設現金」。
    var isUsingDefaultPayment: Bool { defaultedPayment != nil && payment == defaultedPayment }

    var hasMissingAmount: Bool { includedItems.contains { $0.amount == nil } }

    var total: Int { includedItems.compactMap(\.amount).reduce(0, +) }

    var validationMessage: String? {
        if includedItems.isEmpty { return String(localized: "至少要勾選一個品項", bundle: .l10n) }
        if hasMissingAmount { return String(localized: "請補上紅框品項的金額", bundle: .l10n) }
        if isPaymentMissing {
            return kind == .transfer ? String(localized: "請選擇轉出帳戶", bundle: .l10n) : String(localized: "請選擇付款方式", bundle: .l10n)
        }
        if kind == .transfer {
            if transferTo == .none { return String(localized: "請選擇轉入帳戶", bundle: .l10n) }
            if transferTo == payment { return String(localized: "轉出與轉入不能是同一個帳戶", bundle: .l10n) }
        }
        return nil
    }

    var canSave: Bool { validationMessage == nil }

    /// 是否需要（或可以）讓使用者選擇組合。
    var offersCombo: Bool { sharedTotal != nil && originalItems.count >= 2 && kind != .transfer }

    /// 勾選的品項合併成一筆時，建議的組合金額。
    /// 總額涵蓋整句時，要扣掉沒勾選、而且使用者有講價格的品項。
    func suggestedComboAmount(selected: Set<UUID>) -> Int {
        guard let sharedTotal else { return 0 }
        guard sharedTotalCoversAll else { return sharedTotal }
        let others = originalItems
            .filter { !selected.contains($0.id) && !$0.isAllocated }
            .compactMap(\.amount)
            .reduce(0, +)
        return max(sharedTotal - others, 0)
    }

    /// 把勾選的品項合併成一筆（金額＝組合金額），其餘品項各自計算。
    /// 沒勾選、原本是分配出來的金額會清空，讓使用者自己填。
    func applyCombo(selected: Set<UUID>, amount: Int) {
        let picked = originalItems.filter { selected.contains($0.id) }
        guard !picked.isEmpty else { return }
        var result: [EditableItem] = []
        var inserted = false
        for item in originalItems {
            if selected.contains(item.id) {
                guard !inserted else { continue }
                inserted = true
                if picked.count == 1 {
                    var single = item
                    single.amountText = String(amount)
                    single.isAllocated = false
                    result.append(single)
                } else {
                    result.append(EditableItem(
                        name: picked.map(\.name).filter { !$0.isEmpty }.joined(separator: "＋"),
                        amountText: String(amount),
                        quantity: 1,
                        categoryID: picked.first?.categoryID,
                        isAllocated: false,
                        suggestedCategoryID: picked.first?.categoryID
                    ))
                }
            } else {
                var other = item
                if other.isAllocated {
                    other.amountText = ""
                    other.isAllocated = false
                }
                result.append(other)
            }
        }
        items = result
    }

    /// 不組合：回到解析時的原始品項（平均分配的金額）。
    func resetItems() {
        items = originalItems
    }
}
