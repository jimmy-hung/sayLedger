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
        // 目前只存在本機。有付費開發者帳號後，把 cloudKitDatabase 改成 .automatic
        // 並在 Signing & Capabilities 開啟 iCloud（CloudKit），模型已照 CloudKit 規則設計，不需改 schema。
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            DataSeeder.seedIfNeeded(container.mainContext)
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
                .environment(store)
                .environment(toast)
                .environment(router)
                .environment(entitlements)
                .environment(ads)
        }
        .modelContainer(container)
    }
}
