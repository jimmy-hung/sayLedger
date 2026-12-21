import SayLedgerCore
import SwiftData
import SwiftUI

struct RecordsView: View {
    @Environment(LedgerStore.self) var store
    @AppStorage(SettingsKey.monthStartDay) var monthStartDay = 1
    @State var filter = RecordFilter()
    @State var searchText = ""
    @State var searchKey = ""
    @State var showsFilter = false

    var body: some View {
        NavigationStack {
            RecordsList(range: filter.dayRange(startDay: monthStartDay, today: store.today), filter: filter, searchKey: searchKey)
                .navigationTitle("明細")
                .safeAreaInset(edge: .bottom, spacing: 0) { AdBannerSlot() }
                .searchable(text: $searchText, prompt: "搜尋品項、分類、標籤、商家、金額")
                .onSubmit(of: .search) { Telemetry.tap("search_submit", screen: "records") }
                // debounce：使用者停止輸入 250ms 後才重新篩選；輸入新字時舊的 task 會被自動取消
                .task(id: searchText) {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    searchKey = TextNormalizer.searchKey(searchText)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("期間", selection: $filter.period) {
                                ForEach(RecordFilter.Period.allCases) { Text($0.displayName).tag($0) }
                            }
                        } label: {
                            Label(filter.period.displayName, systemImage: "calendar")
                        }
                        .onChange(of: filter.period) { Telemetry.tap("period_menu", screen: "records") }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Telemetry.tap("filter", screen: "records")
                            showsFilter = true
                        } label: {
                            Image(systemName: filter.activeConditionCount > 0
                                  ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("篩選")
                    }
                }
                .sheet(isPresented: $showsFilter) {
                    RecordFilterView(filter: $filter)
                }
        }
    }
}

/// 依日期分組的明細清單。
private struct RecordsList: View {
    let filter: RecordFilter
    let searchKey: String

    @Environment(LedgerStore.self) var store
    @Environment(ToastCenter.self) var toast
    @Query var transactions: [LedgerTransaction]
    @State var editing: LedgerTransaction?

    init(range: ClosedRange<DayKey>?, filter: RecordFilter, searchKey: String) {
        self.filter = filter
        self.searchKey = searchKey
        let lower = range?.lowerBound.rawValue ?? 0
        let upper = range?.upperBound.rawValue ?? 99_999_999
        _transactions = Query(
            filter: #Predicate<LedgerTransaction> { $0.deletedAt == nil && $0.dayKey >= lower && $0.dayKey <= upper },
            sort: [SortDescriptor(\LedgerTransaction.dayKey, order: .reverse),
                   SortDescriptor(\LedgerTransaction.createdAt, order: .reverse)]
        )
    }

    private var filtered: [LedgerTransaction] {
        transactions.filter { filter.matches($0, searchKey: searchKey) }
    }

    var body: some View {
        let items = filtered
        let sections = RecordSection.build(from: items)
        let totals = LedgerAnalytics.totals(items)

        List {
            if !filterChips.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack { ForEach(filterChips, id: \.self) { Text($0).font(.caption) .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.tint.opacity(0.12), in: Capsule()) } }
                    }
                }
            }

            Section {
                HStack {
                    Text("共 \(items.count) 筆").foregroundStyle(.secondary)
                    Spacer()
                    Text("收入 ").foregroundStyle(.secondary)
                    MoneyText(amount: totals.income, kind: .income)
                    Text("支出 ").foregroundStyle(.secondary)
                    MoneyText(amount: totals.expense, kind: .expense)
                }
                .font(.caption)
            }

            ForEach(sections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        switch entry {
                        case .single(let transaction):
                            row(for: transaction)
                        case .group(_, let members):
                            GroupRow(members: members) { row(for: $0) }
                                .swipeActions(edge: .trailing) {
                                    Button("刪除整組", systemImage: "trash", role: .destructive) {
                                        Telemetry.tap("swipe_delete_group", screen: "records")
                                        delete(members)
                                    }
                                }
                        }
                    }
                } header: {
                    HStack {
                        Text(Formatters.dayTitle(section.day, today: store.today, calendar: store.calendar))
                        Spacer()
                        if section.expense > 0 { MoneyText(amount: section.expense, kind: .expense, signed: true) }
                        if section.income > 0 { MoneyText(amount: section.income, kind: .income, signed: true) }
                    }
                    .font(.caption)
                }
            }
        }
        .themedScreen()
        .overlay {
            if items.isEmpty {
                EmptyHint(symbol: "tray", title: String(localized: "沒有符合的紀錄", bundle: .l10n),
                          message: String(localized: "換個期間或篩選條件試試。", bundle: .l10n), mood: .confused)
            }
        }
        .sheet(item: $editing) { transaction in
            NavigationStack { TransactionFormView(mode: .edit(transaction)) }
        }
    }

    private func row(for transaction: LedgerTransaction) -> some View {
        Button {
            Telemetry.tap("record_row", screen: "records")
            editing = transaction
        } label: {
            TransactionRow(transaction: transaction, showsDate: false)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button("刪除", systemImage: "trash", role: .destructive) {
                Telemetry.tap("swipe_delete", screen: "records")
                delete([transaction])
            }
            Button("編輯", systemImage: "pencil") {
                Telemetry.tap("swipe_edit", screen: "records")
                editing = transaction
            }
                .tint(Theme.primary)
        }
    }

    private func delete(_ targets: [LedgerTransaction]) {
        store.softDelete(targets)
        let message = targets.count > 1
            ? String(localized: "已刪除 \(targets.count) 筆", bundle: .l10n)
            : String(localized: "已刪除「\(targets[0].displayName)」", bundle: .l10n)
        toast.show(message, actionTitle: String(localized: "復原", bundle: .l10n)) { [store] in
            store.restore(targets)
        }
    }

    private var filterChips: [String] {
        var chips: [String] = []
        if !filter.kinds.isEmpty {
            chips.append(filter.kinds.map(\.localizedName).sorted().formatted(.list(type: .and).locale(L10n.locale)))
        }
        if !filter.categoryIDs.isEmpty { chips.append(String(localized: "分類 \(filter.categoryIDs.count) 個", bundle: .l10n)) }
        if !filter.accountIDs.isEmpty { chips.append(String(localized: "帳戶 \(filter.accountIDs.count) 個", bundle: .l10n)) }
        if filter.minAmount != nil || filter.maxAmount != nil {
            let lower = filter.minAmount.map(String.init) ?? "0"
            let upper = filter.maxAmount.map(String.init) ?? "∞"
            chips.append(String(localized: "金額 \(lower)～\(upper)", bundle: .l10n))
        }
        return chips
    }
}

// MARK: - 分組

enum RecordEntry: Identifiable {
    case single(LedgerTransaction)
    case group(UUID, [LedgerTransaction])

    var id: String {
        switch self {
        case .single(let transaction): transaction.id.uuidString
        case .group(let groupID, _): "group-" + groupID.uuidString
        }
    }
}

struct RecordSection: Identifiable {
    let day: DayKey
    let entries: [RecordEntry]
    let income: Int
    let expense: Int

    var id: Int { day.rawValue }

    /// 依日期分組；同一天內相同 groupID 合併成一列。輸入需已依日期由新到舊排序。
    static func build(from transactions: [LedgerTransaction]) -> [RecordSection] {
        var sections: [RecordSection] = []
        var index = 0
        while index < transactions.count {
            let dayKey = transactions[index].dayKey
            var dayItems: [LedgerTransaction] = []
            while index < transactions.count, transactions[index].dayKey == dayKey {
                dayItems.append(transactions[index])
                index += 1
            }
            var entries: [RecordEntry] = []
            var seenGroups: [UUID: Int] = [:]
            var groupMembers: [UUID: [LedgerTransaction]] = [:]
            for item in dayItems {
                if let groupID = item.groupID {
                    groupMembers[groupID, default: []].append(item)
                    if seenGroups[groupID] == nil {
                        seenGroups[groupID] = entries.count
                        entries.append(.group(groupID, []))
                    }
                } else {
                    entries.append(.single(item))
                }
            }
            entries = entries.map { entry in
                guard case .group(let groupID, _) = entry, let members = groupMembers[groupID] else { return entry }
                return members.count == 1 ? .single(members[0]) : .group(groupID, members)
            }
            let totals = LedgerAnalytics.totals(dayItems)
            sections.append(RecordSection(day: DayKey(rawValue: dayKey), entries: entries,
                                          income: totals.income, expense: totals.expense))
        }
        return sections
    }
}

// MARK: - 列

struct TransactionRow: View {
    let transaction: LedgerTransaction
    let showsDate: Bool

    var body: some View {
        HStack(spacing: 12) {
            if transaction.kind == .transfer {
                Image(systemName: "arrow.left.arrow.right")
                    .frame(width: 36, height: 36)
                    .background(.secondary.opacity(0.15), in: Circle())
            } else {
                CategoryBadge(icon: transaction.category?.icon ?? "❔", colorHex: transaction.category?.colorHex ?? "#94A3B8")
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(transaction.displayName).font(.body)
                    if transaction.quantity > 1 {
                        Text("×\(transaction.quantity)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(amount: transaction.amount, kind: transaction.kind, signed: true)
                if transaction.isAllocatedAmount {
                    Text("分配金額").font(.caption2).foregroundStyle(Theme.warning)
                }
            }
        }
        .contentShape(Rectangle())
        .frame(minHeight: 44)
    }

    private var subtitle: String {
        var parts: [String] = []
        if showsDate { parts.append("\(transaction.day.month)/\(transaction.day.day)") }
        if transaction.kind == .transfer {
            parts.append("\(transaction.account?.name ?? "?") → \(transaction.toAccount?.name ?? "?")")
        } else {
            if let category = transaction.category?.name { parts.append(category) }
            if let account = transaction.account?.name { parts.append(account) }
        }
        if !transaction.merchant.isEmpty { parts.append(transaction.merchant) }
        if !transaction.tagList.isEmpty { parts.append(transaction.tagList.map { "#\($0.name)" }.joined(separator: " ")) }
        if !transaction.memo.isEmpty { parts.append(transaction.memo) }
        return parts.joined(separator: "・")
    }
}

/// 同一次消費的多品項：一列顯示「商家・N 項・合計」，可展開逐項。
private struct GroupRow<RowContent: View>: View {
    let members: [LedgerTransaction]
    @ViewBuilder let row: (LedgerTransaction) -> RowContent
    @State var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(members) { row($0) }
        } label: {
            HStack {
                CategoryBadge(icon: "🧾", colorHex: "#64748B")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(members.compactMap(\.account?.name).first ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                MoneyText(amount: members.reduce(0) { $0 + $1.amount }, kind: members.first?.kind, signed: true)
            }
        }
    }

    private var title: String {
        let merchant = members.first?.merchant ?? ""
        let head = merchant.isEmpty ? String(localized: "多品項", bundle: .l10n) : merchant
        return head + String(localized: "・\(members.count) 項", bundle: .l10n)
    }
}
