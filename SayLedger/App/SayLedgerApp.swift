import SwiftData
import SwiftUI

@main
struct SayLedgerApp: App {
    private let container: ModelContainer
    @State var store: LedgerStore
    @State var toast = ToastCenter()
    @State var router = AppRouter()
    @State var entitlements: EntitlementStore
    @State var ads: AdsCoordinator

    init() {
        // 最先啟動，建立資料庫期間的當機也收得到
        Telemetry.configure()
        let schema = Schema([
            LedgerTransaction.self,
            LedgerAccount.self,
            LedgerCategory.self,
            LedgerTag.self,
            LedgerBudget.self,
            ParseRule.self
        ])
        // 透過 iCloud（CloudKit 私有資料庫）同步；模型已照 CloudKit 規則設計。
        do {
            let (container, isSyncing) = try CloudSync.makeContainer(schema: schema)
            DataSeeder.seedIfNeeded(container.mainContext)
            if isSyncing { CloudDeduplicator.run(container.mainContext) }
            self.container = container
            let store = LedgerStore(context: container.mainContext)
            let entitlements = EntitlementStore()
            let ads = AdsCoordinator(policy: AdPolicy(), entitlements: entitlements, network: GoogleAdNetwork())
            store.onTransactionsCreated = { [weak ads] count in ads?.recordsCreated(count) }
            _store = State(initialValue: store)
            _entitlements = State(initialValue: entitlements)
            _ads = State(initialValue: ads)
        } catch {
            Telemetry.record(error, context: "model_container")
            fatalError("無法建立資料庫：\(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .task { await mergeAfterCloudImports() }
                .environment(store)
                .environment(toast)
                .environment(router)
                .environment(entitlements)
                .environment(ads)
        }
        .modelContainer(container)
    }

    /// iCloud 每次匯入完，合併新裝置預設資料和同步下來的資料。
    private func mergeAfterCloudImports() async {
        await CloudSync.observeImports {
            let removed = CloudDeduplicator.run(container.mainContext)
            if removed > 0 { Telemetry.log(.cloudDedupe(removed: removed)) }
        }
    }
}
