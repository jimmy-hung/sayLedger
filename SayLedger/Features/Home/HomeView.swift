import Charts
import SayLedgerCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(LedgerStore.self) var store
    @AppStorage(SettingsKey.monthStartDay) var monthStartDay = 1
    @AppStorage(SettingsKey.privacyMode) var privacyMode = false
    @State var month: LedgerMonth?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    MonthSwitcher(month: monthBinding, startDay: monthStartDay)
                    HomeContent(month: currentMonth, startDay: monthStartDay)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .themedScreen()
            .navigationTitle("隨口記")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Telemetry.tap("privacy_toggle", screen: "home")
                        privacyMode.toggle()
                    } label: {
                        Image(systemName: privacyMode ? "eye.slash" : "eye")
                    }
                    .accessibilityLabel(privacyMode ? "顯示金額" : "隱藏金額")
                }
            }
        }
    }

    private var currentMonth: LedgerMonth {
        month ?? PeriodCalculator.month(containing: store.today, startDay: monthStartDay)
    }

    private var monthBinding: Binding<LedgerMonth> {
        Binding(get: { currentMonth }, set: { month = $0 })
    }
}

/// 依帳務月份查詢（@Query 的條件要在 init 建立，所以拆成子 View）。
private struct HomeContent: View {
    let month: LedgerMonth
    let startDay: Int
    let range: ClosedRange<DayKey>
    let previousRange: ClosedRange<DayKey>

    @Environment(LedgerStore.self) var store
    @AppStorage(SettingsKey.privacyMode) var privacyMode = false
    @Query var transactions: [LedgerTransaction]
    @Query var budgets: [LedgerBudget]
    @Query var recent: [LedgerTransaction]
    @Query(sort: \LedgerCategory.sortOrder) var categories: [LedgerCategory]
    @State var editing: LedgerTransaction?

    init(month: LedgerMonth, startDay: Int) {
        self.month = month
        self.startDay = startDay
        let range = PeriodCalculator.range(for: month, startDay: startDay)
        let previousRange = PeriodCalculator.range(for: month.adding(months: -1), startDay: startDay)
        self.range = range
        self.previousRange = previousRange

        let lower = previousRange.lowerBound.rawValue
        let upper = range.upperBound.rawValue
        _transactions = Query(
            filter: #Predicate<LedgerTransaction> { $0.deletedAt == nil && $0.dayKey >= lower && $0.dayKey <= upper },
            sort: [SortDescriptor(\LedgerTransaction.dayKey, order: .reverse)]
        )

        var recentDescriptor = FetchDescriptor<LedgerTransaction>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\LedgerTransaction.dayKey, order: .reverse),
                     SortDescriptor(\LedgerTransaction.createdAt, order: .reverse)]
        )
        recentDescriptor.fetchLimit = 10
        _recent = Query(recentDescriptor)
    }

    private var current: (income: Int, expense: Int) { LedgerAnalytics.totals(transactions, in: range) }

    var body: some View {
        if recent.isEmpty {
            EmptyHint(symbol: "mic.circle", title: String(localized: "還沒有任何紀錄", bundle: .l10n),
                      message: String(localized: "點下方中間的「記一筆」，說一句「午餐牛肉麵180用現金」就好。", bundle: .l10n))
                .padding(.top, 40)
        } else {
            let state = mascotState
            Card {
                MascotGreetingCard(baseMood: state.mood, greeting: state.greeting)
            }
            balanceCard
            budgetCard
            categoryCard
            recentCard
        }
    }

    // MARK: - 吉祥物

    /// 吉祥物的心情跟著帳本狀態走：太久沒記帳在睡覺、超支大哭、快超支擔心。
    private var mascotState: (mood: MascotMood, greeting: String) {
        let today = store.today
        if let latest = recent.first, latest.day < today,
           PeriodCalculator.dayCount(of: latest.day...today) > 4 {
            return (.sleeping, String(localized: "呼…好久不見，記一筆叫醒我吧", bundle: .l10n))
        }
        if let total = budgets.first(where: { $0.categoryID == nil }), total.amount > 0 {
            let ratio = Double(current.expense) / Double(total.amount)
            if ratio >= 1 { return (.crying, String(localized: "嗚…這個月超支了，下個月一起加油", bundle: .l10n)) }
            if ratio >= 0.8 { return (.worried, String(localized: "預算快用完了，要省一點喔", bundle: .l10n)) }
        }
        return (.idle, String(localized: "今天也要記帳喔！", bundle: .l10n))
    }

    // MARK: - 結餘

    private var balanceCard: some View {
        let totals = current
        let today = store.today
        let elapsedDays = range.contains(today)
            ? PeriodCalculator.dayCount(of: range.lowerBound...today)
            : PeriodCalculator.dayCount(of: range)
        // 與上月「同期」比較：上個月同樣經過的天數
        let previousEnd = previousRange.lowerBound.adding(days: elapsedDays - 1)
        let previousSoFar = previousRange.lowerBound...min(previousEnd, previousRange.upperBound)
        let previousExpense = LedgerAnalytics.totals(transactions, in: previousSoFar).expense
        let difference = totals.expense - previousExpense

        return Card {
            VStack(alignment: .leading, spacing: 4) {
                Text("本月結餘").font(.subheadline).foregroundStyle(.secondary)
                MoneyText(amount: totals.income - totals.expense, signed: false)
                    .font(.system(size: 34, weight: .bold))
            }
            HStack {
                labeledAmount(String(localized: "收入", bundle: .l10n), totals.income, kind: .income)
                Spacer()
                labeledAmount(String(localized: "支出", bundle: .l10n), totals.expense, kind: .expense)
                Spacer()
                labeledAmount(String(localized: "日均支出", bundle: .l10n), totals.expense / max(elapsedDays, 1), kind: nil)
            }
            if previousExpense > 0 {
                Label {
                    // 整句分開寫，「多／少」不能當參數塞進去（其他語言語序不同）
                    if difference >= 0 {
                        Text("比上月同期多花 \(masked(abs(difference)))")
                    } else {
                        Text("比上月同期少花 \(masked(abs(difference)))")
                    }
                } icon: {
                    Image(systemName: difference >= 0 ? "arrow.up.right" : "arrow.down.right")
                }
                .font(.caption)
                .foregroundStyle(difference > 0 ? Theme.expense : Theme.income)
            }
        }
    }

    private func labeledAmount(_ title: String, _ amount: Int, kind: TransactionKind?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            MoneyText(amount: amount, kind: kind).font(.headline)
        }
    }

    // MARK: - 預算

    @ViewBuilder
    private var budgetCard: some View {
        if let total = budgets.first(where: { $0.categoryID == nil }), total.amount > 0 {
            let spent = current.expense
            let ratio = Double(spent) / Double(total.amount)
            let remainingDays = max(PeriodCalculator.remainingDays(in: range, today: store.today), 1)
            let left = total.amount - spent
            Card(String(localized: "預算", bundle: .l10n)) {
                ProgressView(value: min(ratio, 1))
                    .tint(budgetColor(ratio))
                HStack {
                    Text("已用 \(Int(ratio * 100))%").foregroundStyle(budgetColor(ratio))
                    Spacer()
                    if left >= 0 {
                        Text("剩 \(masked(left))・每日可花 \(masked(left / remainingDays))")
                    } else {
                        Text("超支 \(masked(-left))")
                    }
                }
                .font(.subheadline)
                .monospacedDigit()

                ForEach(nearLimitCategories) { item in
                    HStack {
                        Text(item.id)
                        Spacer()
                        Text("\(Int(item.ratio * 100))%").foregroundStyle(budgetColor(item.ratio))
                    }
                    .font(.caption)
                }
            }
        }
    }

    private struct BudgetAlert: Identifiable {
        let id: String
        let ratio: Double
    }

    private func masked(_ amount: Int) -> String {
        privacyMode ? "$ ••••" : Formatters.money(amount)
    }

    private var nearLimitCategories: [BudgetAlert] {
        let spending = LedgerAnalytics.byCategory(transactions, kind: .expense, in: range)
        return budgets.compactMap { budget in
            guard let categoryID = budget.categoryID, budget.amount > 0,
                  let category = categories.first(where: { $0.id == categoryID }) else { return nil }
            let spent = spending.first { $0.categoryID == categoryID }?.amount ?? 0
            let ratio = Double(spent) / Double(budget.amount)
            return ratio >= 0.8 ? BudgetAlert(id: category.label, ratio: ratio) : nil
        }
    }

    private func budgetColor(_ ratio: Double) -> Color {
        if ratio >= 1 { return Theme.expense }
        if ratio >= 0.8 { return Theme.warning }
        return Theme.primary
    }

    // MARK: - 支出分布

    @ViewBuilder
    private var categoryCard: some View {
        let totals = LedgerAnalytics.byCategory(transactions, kind: .expense, in: range)
        if !totals.isEmpty {
            let top = Array(totals.prefix(5))
            Card(String(localized: "本月支出分布", bundle: .l10n)) {
                HStack(alignment: .center, spacing: 16) {
                    Chart(LedgerAnalytics.collapse(totals)) { item in
                        SectorMark(angle: .value("金額", item.amount), innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(Color(hex: item.colorHex))
                    }
                    .frame(width: 110, height: 110)
                    .accessibilityLabel("支出分布圓餅圖")

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(top) { item in
                            HStack(spacing: 6) {
                                Circle().fill(Color(hex: item.colorHex)).frame(width: 8, height: 8)
                                Text("\(item.icon) \(item.name)").font(.subheadline).lineLimit(1)
                                Spacer(minLength: 4)
                                MoneyText(amount: item.amount, compact: true).font(.subheadline)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 近期紀錄

    private var recentCard: some View {
        Card(String(localized: "近期紀錄", bundle: .l10n)) {
            ForEach(recent) { transaction in
                Button {
                    Telemetry.tap("recent_record", screen: "home")
                    editing = transaction
                } label: {
                    TransactionRow(transaction: transaction, showsDate: true)
                }
                .buttonStyle(.plain)
                if transaction.id != recent.last?.id { Divider() }
            }
        }
        .sheet(item: $editing) { transaction in
            NavigationStack {
                TransactionFormView(mode: .edit(transaction))
            }
        }
    }
}
