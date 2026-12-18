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
    @State var selection: TabID = .home
    @AppStorage(SettingsKey.appearance) var appearance = AppearanceMode.system.rawValue

    var body: some View {
        @Bindable var router = router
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
        }
        // 「記一筆」不是真的分頁：點了就打開記帳面板，並留在原本的分頁
        .onChange(of: selection) { oldValue, newValue in
            guard newValue == .capture else { return }
            selection = oldValue
            router.isCapturing = true
        }
        .sheet(isPresented: $router.isCapturing) {
            CaptureView(store: store)
                .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
        }
        .tint(Theme.primary)
        .fontDesign(Theme.style.fontDesign)
        .preferredColorScheme(AppearanceMode(rawValue: appearance)?.colorScheme)
    }
}
