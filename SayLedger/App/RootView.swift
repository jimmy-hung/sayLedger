import SwiftUI

/// 底部 5 格：首頁／明細／記一筆（中央）／統計／我的。
struct RootView: View {
    enum TabID: Hashable {
        case home
        case records
        case capture
        case stats
        case settings
    }

    @Environment(LedgerStore.self) var store
    @Environment(AppRouter.self) var router
    @Environment(AdsCoordinator.self) var ads
    @Environment(EntitlementStore.self) var entitlements
    @Environment(\.scenePhase) var scenePhase
    @State var selection: TabID = .home
    @AppStorage(SettingsKey.appearance) var appearance = AppearanceMode.system.rawValue
    /// 介面語言（空字串＝跟隨系統）。改變時整個畫面重建，所有文字立即換成新語言。
    @AppStorage(L10n.storageKey) var languageRaw = ""
    @AppStorage(Announcements.lastSeenKey) var lastSeenAnnouncement = ""

    var body: some View {
        @Bindable var router = router
        @Bindable var ads = ads
        TabView(selection: $selection) {
            Tab("首頁", systemImage: "house", value: TabID.home) {
                HomeView()
            }
            Tab("明細", systemImage: "list.bullet.rectangle", value: TabID.records) {
                RecordsView()
            }
            Tab("記一筆", systemImage: "mic.circle.fill", value: TabID.capture) {
                Color.clear
            }
            Tab("統計", systemImage: "chart.pie", value: TabID.stats) {
                StatsView()
            }
            Tab("我的", systemImage: "person.crop.circle", value: TabID.settings) {
                SettingsView()
            }
            .badge(Announcements.hasUnread(lastSeen: lastSeenAnnouncement) ? Text("1") : nil)
        }
        .environment(\.locale, L10n.locale)
        .id(languageRaw)
        // 「記一筆」不是真的分頁：點了就打開記帳面板，並留在原本的分頁
        .onChange(of: selection) { oldValue, newValue in
            Telemetry.tap("tab_\(newValue)", screen: "tab_bar")
            guard newValue == .capture else {
                Telemetry.screen("\(newValue)")
                return
            }
            selection = oldValue
            router.isCapturing = true
        }
        .sheet(isPresented: $router.isCapturing, onDismiss: {
            // 記帳面板關閉＝自然的轉換點，才考慮全螢幕廣告或獎勵邀請
            Task { await ads.captureFlowDidFinish() }
        }, content: {
            CaptureView(store: store)
                .presentationDragIndicator(.visible)
        })
        .sheet(isPresented: $ads.showsRewardInvite) {
            RewardInviteSheet()
        }
        .task {
            Telemetry.screen("\(selection)")
            // 先確認是否已購買「移除廣告」，再決定要不要初始化廣告 SDK
            await entitlements.refresh()
            await ads.start()
        }
        .onChange(of: entitlements.hasRemovedAds) {
            Task { await ads.entitlementsChanged() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { ads.appBecameActive() }
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
        }
        .tint(Theme.primary)
        .fontDesign(Theme.style.fontDesign)
        .preferredColorScheme(AppearanceMode(rawValue: appearance)?.colorScheme)
    }
}
