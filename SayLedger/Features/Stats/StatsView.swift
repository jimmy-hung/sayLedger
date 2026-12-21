import Charts
import SayLedgerCore
import SwiftData
import SwiftUI

struct StatsView: View {
    @Environment(LedgerStore.self) var store
    @AppStorage(SettingsKey.monthStartDay) var monthStartDay = 1
    @State var month: LedgerMonth?
    @State var kind: TransactionKind = .expense

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    MonthSwitcher(month: monthBinding, startDay: monthStartDay)
                    Picker("類型", selection: $kind) {
                        Text("支出").tag(TransactionKind.expense)
                        Text("收入").tag(TransactionKind.income)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { Telemetry.tap("kind_\(kind.rawValue)", screen: "stats") }
                    StatsContent(month: currentMonth, startDay: monthStartDay, kind: kind)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .themedScreen()
            .navigationTitle("統計")
            .safeAreaInset(edge: .bottom, spacing: 0) { AdBannerSlot() }
        }
    }

    private var currentMonth: LedgerMonth {
        month ?? PeriodCalculator.month(containing: store.today, startDay: monthStartDay)
    }

    private var monthBinding: Binding<LedgerMonth> {
        Binding(get: { currentMonth }, set: { month = $0 })
    }
}

private struct StatsContent: View {
    let month: LedgerMonth
    let startDay: Int
    let kind: TransactionKind
    let range: ClosedRange<DayKey>
    let trendMonths: [LedgerMonth]

    @Environment(LedgerStore.self) var store
    @Query var transactions: [LedgerTransaction]
    @Query var budgets: [LedgerBudget]
    @State var showsTable = false

    init(month: LedgerMonth, startDay: Int, kind: TransactionKind) {
        self.month = month
        self.startDay = startDay
        self.kind = kind
        let range = PeriodCalculator.range(for: month, startDay: startDay)
        self.range = range
        let months = (0..<6).map { month.adding(months: $0 - 5) }
        self.trendMonths = months
        let lower = PeriodCalculator.range(for: months[0], startDay: startDay).lowerBound.rawValue
        let upper = range.upperBound.rawValue
        _transactions = Query(
            filter: #Predicate<LedgerTransaction> { $0.deletedAt == nil && $0.dayKey >= lower && $0.dayKey <= upper },
            sort: [SortDescriptor(\LedgerTransaction.dayKey)]
        )
    }

    private var accent: Color { Theme.color(for: kind) }

    var body: some View {
        let categoryTotals = LedgerAnalytics.byCategory(transactions, kind: kind, in: range)
        let periodTotal = categoryTotals.reduce(0) { $0 + $1.amount }
        let daily = LedgerAnalytics.daily(transactions, kind: kind, range: range, calendar: store.calendar)
        let monthly = LedgerAnalytics.monthly(transactions, months: trendMonths, startDay: startDay, calendar: store.calendar)

        summaryCard(total: periodTotal, days: daily.count)

        if categoryTotals.isEmpty {
            EmptyHint(symbol: "chart.pie", title: String(localized: "這個月還沒有\(kind.localizedName)", bundle: .l10n),
                      message: String(localized: "記幾筆之後這裡就會出現圖表。", bundle: .l10n))
        } else {
            donutCard(categoryTotals, total: periodTotal)
            rankingCard(categoryTotals, total: periodTotal)
            dailyCard(daily)
        }
        trendCard(monthly)
    }

    // MARK: - 摘要

    private func summaryCard(total: Int, days: Int) -> some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本期\(kind.localizedName)").font(.subheadline).foregroundStyle(.secondary)
                    MoneyText(amount: total, kind: kind).font(.system(size: 30, weight: .bold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("日均").font(.subheadline).foregroundStyle(.secondary)
                    MoneyText(amount: total / max(days, 1)).font(.headline)
                }
            }
        }
    }

    // MARK: - 分類占比

    private func donutCard(_ totals: [CategoryTotal], total: Int) -> some View {
        let collapsed = LedgerAnalytics.collapse(totals)
        return Card(String(localized: "分類占比", bundle: .l10n)) {
            Chart(collapsed) { item in
                SectorMark(angle: .value("金額", item.amount), innerRadius: .ratio(0.6), angularInset: 1.5)
                    .foregroundStyle(Color(hex: item.colorHex))
                    .accessibilityLabel(item.name)
                    .accessibilityValue("\(percent(item.amount, of: total))%")
            }
            .frame(height: 220)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    Text("合計").font(.caption).foregroundStyle(.secondary)
                    MoneyText(amount: total, compact: true).font(.headline)
                }
            }

            DisclosureGroup("資料表", isExpanded: $showsTable) {
                ForEach(collapsed) { item in
                    HStack {
                        Text("\(item.icon) \(item.name)")
                        Spacer()
                        Text("\(percent(item.amount, of: total))%").foregroundStyle(.secondary)
                        MoneyText(amount: item.amount).frame(minWidth: 80, alignment: .trailing)
                    }
                    .font(.subheadline)
                }
            }
            .font(.subheadline)
        }
    }

    // MARK: - 分類排行

    private func rankingCard(_ totals: [CategoryTotal], total: Int) -> some View {
        Card(String(localized: "分類排行", bundle: .l10n)) {
            ForEach(totals) { item in
                NavigationLink {
                    CategoryRecordsView(categoryID: item.categoryID, title: item.name, range: range)
                        .onAppear { Telemetry.tap("category_drilldown", screen: "stats") }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(item.icon) \(item.name)")
                            Spacer()
                            MoneyText(amount: item.amount)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        GeometryReader { proxy in
                            Capsule()
                                .fill(Color(hex: item.colorHex))
                                .frame(width: proxy.size.width * CGFloat(item.amount) / CGFloat(max(totals.first?.amount ?? 1, 1)))
                        }
                        .frame(height: 6)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 每日走勢

    private func dailyCard(_ daily: [DailyTotal]) -> some View {
        let budget = budgets.first { $0.categoryID == nil }?.amount ?? 0
        let dailyBudget = kind == .expense && budget > 0 ? budget / max(daily.count, 1) : 0
        return Card(String(localized: "每日走勢", bundle: .l10n)) {
            Chart {
                ForEach(daily) { item in
                    BarMark(x: .value("日期", item.date, unit: .day), y: .value("金額", item.amount))
                        .foregroundStyle(accent.gradient)
                }
                if dailyBudget > 0 {
                    RuleMark(y: .value("每日平均預算", dailyBudget))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Theme.warning)
                        .annotation(position: .top, alignment: .trailing) {
                            Text("每日預算").font(.caption2).foregroundStyle(Theme.warning)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
                }
            }
            .frame(height: 180)
        }
    }

    // MARK: - 收支趨勢

    private func trendCard(_ monthly: [MonthlyTotal]) -> some View {
        Card(String(localized: "近 6 個月收支", bundle: .l10n)) {
            Chart {
                ForEach(monthly) { item in
                    LineMark(x: .value("月份", monthLabel(item.month)), y: .value("金額", item.income))
                        .foregroundStyle(by: .value("類型", incomeLabel))
                        .symbol(by: .value("類型", incomeLabel))
                    LineMark(x: .value("月份", monthLabel(item.month)), y: .value("金額", item.expense))
                        .foregroundStyle(by: .value("類型", expenseLabel))
                        .symbol(by: .value("類型", expenseLabel))
                }
            }
            .chartForegroundStyleScale([incomeLabel: Theme.income, expenseLabel: Theme.expense])
            .frame(height: 200)
        }
    }

    private var incomeLabel: String { TransactionKind.income.localizedName }
    private var expenseLabel: String { TransactionKind.expense.localizedName }

    /// 圖表 X 軸的月份（中文「12月」、英文「Dec」）。
    private func monthLabel(_ month: LedgerMonth) -> String {
        DayKey(year: month.year, month: month.month, day: 1).date().formatted(.dateTime.month(.abbreviated).locale(L10n.locale))
    }

    private func percent(_ amount: Int, of total: Int) -> Int {
        guard total > 0 else { return 0 }
        return Int((Double(amount) / Double(total) * 100).rounded())
    }
}

/// 點分類排行進入：該分類在本期的紀錄。
private struct CategoryRecordsView: View {
    let title: String
    @Query var transactions: [LedgerTransaction]

    init(categoryID: UUID?, title: String, range: ClosedRange<DayKey>) {
        self.title = title
        let lower = range.lowerBound.rawValue
        let upper = range.upperBound.rawValue
        let target = categoryID
        _transactions = Query(
            filter: #Predicate<LedgerTransaction> {
                $0.deletedAt == nil && $0.dayKey >= lower && $0.dayKey <= upper && $0.category?.id == target
            },
            sort: [SortDescriptor(\LedgerTransaction.dayKey, order: .reverse)]
        )
    }

    var body: some View {
        List(transactions) { transaction in
            TransactionRow(transaction: transaction, showsDate: true)
        }
        .navigationTitle(title)
    }
}
