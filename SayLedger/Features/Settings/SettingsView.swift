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
    @AppStorage(L10n.storageKey) var languageRaw = ""
    @AppStorage(L10n.parsingStorageKey) var parsingRaw = ""
    @AppStorage(Announcements.lastSeenKey) var lastSeenAnnouncement = ""
    @State private var showsPrivacyPolicy = false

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
                    NavigationLink {
                        AccountsView().onAppear { Telemetry.tap("accounts", screen: "settings") }
                    } label: {
                        Label("帳戶／付款方式", systemImage: "creditcard")
                    }
                    NavigationLink {
                        CategoriesView().onAppear { Telemetry.tap("categories", screen: "settings") }
                    } label: {
                        Label("分類", systemImage: "square.grid.2x2")
                    }
                    NavigationLink {
                        TagsView().onAppear { Telemetry.tap("tags", screen: "settings") }
                    } label: {
                        Label("標籤", systemImage: "number")
                    }
                    NavigationLink {
                        BudgetView().onAppear { Telemetry.tap("budget", screen: "settings") }
                    } label: {
                        Label("預算", systemImage: "target")
                    }
                }

                Section("資料") {
                    NavigationLink {
                        DataManagementView().onAppear { Telemetry.tap("data_management", screen: "settings") }
                    } label: {
                        Label("匯出／備份／還原", systemImage: "externaldrive")
                    }
                    NavigationLink {
                        TrashView().onAppear { Telemetry.tap("trash", screen: "settings") }
                    } label: {
                        Label("回收桶", systemImage: "trash")
                    }
                }

                AdFreeSettingsSection()

                Section("外觀與角色") {
                    NavigationLink {
                        AppearanceSettingsView()
                            .onAppear { Telemetry.tap("appearance_theme", screen: "settings") }
                    } label: {
                        HStack(spacing: 12) {
                            MascotView(mood: .idle, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("風格與吉祥物")
                                Text("\(AppearanceStore.shared.currentTheme.displayName)・\(AppearanceStore.shared.mascot.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink {
                        AnnouncementsView()
                            .onAppear { Telemetry.tap("announcements", screen: "settings") }
                    } label: {
                        HStack {
                            Label("公告", systemImage: "megaphone")
                            Spacer()
                            if Announcements.hasUnread(lastSeen: lastSeenAnnouncement) {
                                Text("新").font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(Theme.expense))
                            }
                        }
                    }
                }

                Section {
                    Picker(selection: languageBinding) {
                        ForEach(AppLanguage.allCases) { Text(verbatim: $0.nativeName).tag($0) }
                    } label: {
                        Label("語言", systemImage: "globe")
                    }
                } header: {
                    Text("語言 Language")
                } footer: {
                    Text("記帳解析目前支援中文和英文，詳見「公告」。")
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
                    Picker("記帳語言", selection: parsingBinding) {
                        ForEach(ParsingLanguage.allCases) { Text(verbatim: $0.displayName).tag($0) }
                    }
                    Toggle("打開記一筆時自動聆聽", isOn: $autoListen)
                    Stepper(value: $silenceSeconds, in: 1...5, step: 0.5) {
                        Text("說完停頓 \(silenceSeconds.formatted(.number.precision(.fractionLength(0...1)))) 秒自動整理")
                    }
                } header: {
                    Text("語音")
                } footer: {
                    Text("記帳語言決定語音辨識要聽中文還是英文；打字時會自動判斷。語音辨識優先在裝置上進行，不會上傳錄音。")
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
                    if let url = URL(string: "https://jimmy-hung.github.io/app-privacy/sayledger/") {
                        Button {
                            Telemetry.tap("privacy_policy", screen: "settings")
                            showsPrivacyPolicy = true
                        } label: {
                            Label("隱私權政策", systemImage: "hand.raised")
                        }
                        .sheet(isPresented: $showsPrivacyPolicy) {
                            SafariView(url: url).ignoresSafeArea()
                        }
                    }
                    LabeledContent("版本", value: appVersion)
                }
            }
            .themedScreen()
            .navigationTitle("我的")
        }
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: languageRaw) ?? AppLanguage.preferredBySystem() },
            set: { newValue in
                Telemetry.tap("language_\(newValue.rawValue)", screen: "settings")
                languageRaw = newValue.rawValue
            }
        )
    }

    /// 沒選過時跟著介面語言（中文介面聽中文，其他聽英文）。
    private var parsingBinding: Binding<ParsingLanguage> {
        Binding(
            get: { ParsingLanguage(rawValue: parsingRaw) ?? L10n.language.defaultParsingLanguage },
            set: { parsingRaw = $0.rawValue }
        )
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }
}
