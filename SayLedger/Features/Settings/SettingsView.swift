import SwiftData
import SwiftUI

struct SettingsView: View {
    @Query(sort: \LedgerAccount.sortOrder) var accounts: [LedgerAccount]
    @AppStorage(SettingsKey.monthStartDay) var monthStartDay = 1
    @AppStorage(SettingsKey.appearance) var appearance = AppearanceMode.system.rawValue
    @AppStorage(SettingsKey.privacyMode) var privacyMode = false
    @AppStorage(SettingsKey.autoListen) var autoListen = true
    @AppStorage(SettingsKey.silenceSeconds) var silenceSeconds = 2.0
    @AppStorage(SettingsKey.analyticsEnabled) var analyticsEnabled = true

    private var netAssets: Int {
        accounts.filter { $0.includeInTotal && !$0.archived }.map(\.balance).reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("淨資產").font(.subheadline).foregroundStyle(.secondary)
                        MoneyText(amount: netAssets).font(.system(size: 30, weight: .bold))
                    }
                    .padding(.vertical, 4)
                }

                Section("帳本") {
                    NavigationLink { AccountsView() } label: { Label("帳戶／付款方式", systemImage: "creditcard") }
                        .trackTap("accounts", screen: "settings")
                    NavigationLink { CategoriesView() } label: { Label("分類", systemImage: "square.grid.2x2") }
                        .trackTap("categories", screen: "settings")
                    NavigationLink { TagsView() } label: { Label("標籤", systemImage: "number") }
                        .trackTap("tags", screen: "settings")
                    NavigationLink { BudgetView() } label: { Label("預算", systemImage: "target") }
                        .trackTap("budget", screen: "settings")
                }

                Section("資料") {
                    NavigationLink { DataManagementView() } label: { Label("匯出／備份／還原", systemImage: "externaldrive") }
                        .trackTap("data_management", screen: "settings")
                    NavigationLink { TrashView() } label: { Label("回收桶", systemImage: "trash") }
                        .trackTap("trash", screen: "settings")
                }

                AdFreeSettingsSection()

                Section("外觀與角色") {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        HStack(spacing: 12) {
                            MascotView(mood: .idle, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("風格與吉祥物")
                                Text("\(AppearanceStore.shared.currentTheme.name)・\(AppearanceStore.shared.mascot.name)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    .trackTap("appearance_theme", screen: "settings")
                }

                Section {
                    Stepper("每月起始日：\(monthStartDay) 號", value: $monthStartDay, in: 1...28)
                    Picker("外觀", selection: $appearance) {
                        ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0.rawValue) }
                    }
                    Toggle("隱私模式（遮蔽金額）", isOn: $privacyMode)
                } header: {
                    Text("偏好設定")
                } footer: {
                    Text("每月起始日會影響所有「本月」的統計區間，可以設成發薪日。")
                }

                Section {
                    Toggle("打開記一筆時自動聆聽", isOn: $autoListen)
                    Stepper(value: $silenceSeconds, in: 1...5, step: 0.5) {
                        Text("說完停頓 \(silenceSeconds.formatted(.number.precision(.fractionLength(0...1)))) 秒自動整理")
                    }
                } header: {
                    Text("語音")
                } footer: {
                    Text("語音辨識優先在裝置上進行，不會上傳錄音。")
                }

                Section {
                    Toggle("分析與錯誤回報", isOn: $analyticsEnabled)
                        .onChange(of: analyticsEnabled) { Telemetry.applyCollectionPreference() }
                } header: {
                    Text("隱私")
                } footer: {
                    Text("匿名回報功能使用情況與當機紀錄，幫助改善 App。不會上傳你說的原句。")
                }

                Section("關於") {
                    LabeledContent("版本", value: appVersion)
                }
            }
            .themedScreen()
            .navigationTitle("我的")
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }
}
