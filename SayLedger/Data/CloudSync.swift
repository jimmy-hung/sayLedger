import CloudKit
import CoreData
import Foundation
import SwiftData

/// iCloud 同步：資料存在使用者自己的 iCloud 私有資料庫（開發者看不到）。
enum CloudSync {
    static let containerID = "iCloud.tw.sayledger.app"
    /// 這次啟動是否成功開啟 iCloud 同步（失敗會退回只存本機）。
    private(set) static var isEnabled = false

    /// 優先建立 iCloud 同步的資料庫；失敗（例如這個 build 沒有 iCloud 權限）就退回只存本機，避免 App 打不開。
    /// 兩種設定用同一個預設檔案位置，所以退回本機時資料不會不見。
    static func makeContainer(schema: Schema) throws -> (ModelContainer, isSyncing: Bool) {
        do {
            let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .private(containerID))
            let container = try ModelContainer(for: schema, configurations: [cloud])
            isEnabled = true
            return (container, true)
        } catch {
            Telemetry.record(error, context: "cloudkit_container")
            let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            return (try ModelContainer(for: schema, configurations: [local]), false)
        }
    }

    /// 目前 iCloud 帳號狀態，給設定頁顯示。
    static func accountStatus() async -> CKAccountStatus {
        (try? await CKContainer(identifier: containerID).accountStatus()) ?? .couldNotDetermine
    }

    /// 等待 iCloud 每次匯入完成（SwiftData 底層是 NSPersistentCloudKitContainer），每次呼叫 `onImport`。
    static func observeImports(_ onImport: @MainActor () -> Void) async {
        let name = NSPersistentCloudKitContainer.eventChangedNotification
        for await note in NotificationCenter.default.notifications(named: name) {
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  event.type == .import, event.endDate != nil else { continue }
            onImport()
        }
    }
}

/// 合併同步後重複的項目。
///
/// 為什麼會重複：新裝置第一次開 App 會先建立預設分類和帳戶，接著 iCloud 才把舊裝置的資料同步下來，
/// 兩邊都有「飲食」「現金」。
///
/// 留下哪一筆一定要「每台裝置算出來都一樣」（這裡取 UUID 字串最小的），
/// 否則 A 機留 X 刪 Y、B 機留 Y 刪 X，同步後兩筆都不見。
enum CloudDeduplicator {
    @discardableResult
    static func run(_ context: ModelContext) -> Int {
        var removed = 0
        removed += mergeCategories(context)
        removed += mergeAccounts(context)
        removed += mergeTags(context)
        removed += mergeBudgets(context)
        removed += mergeRules(context)
        if removed > 0 {
            do { try context.save() } catch { Telemetry.record(error, context: "cloud_dedupe_save") }
        }
        return removed
    }

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 依 key 分組，每組回傳（留下的, 要合併掉的）。
    private static func groups<T>(_ items: [T], key: (T) -> String, id: (T) -> UUID) -> [(T, [T])] {
        Dictionary(grouping: items, by: key).values.compactMap { group in
            guard group.count > 1 else { return nil }
            let sorted = group.sorted { id($0).uuidString < id($1).uuidString }
            return (sorted[0], Array(sorted.dropFirst()))
        }
    }

    private static func fetch<T: PersistentModel>(_ context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    private static func mergeCategories(_ context: ModelContext) -> Int {
        let all: [LedgerCategory] = fetch(context)
        let budgets: [LedgerBudget] = fetch(context)
        let rules: [ParseRule] = fetch(context)
        var removed = 0
        for (keep, dups) in groups(all, key: { "\($0.typeRaw)|\(key($0.name))" }, id: \.id) {
            for dup in dups {
                for transaction in dup.transactions ?? [] { transaction.category = keep }
                for budget in budgets where budget.categoryID == dup.id { budget.categoryID = keep.id }
                for rule in rules where rule.categoryID == dup.id { rule.categoryID = keep.id }
                keep.archived = keep.archived && dup.archived
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }

    private static func mergeAccounts(_ context: ModelContext) -> Int {
        let all: [LedgerAccount] = fetch(context)
        var removed = 0
        for (keep, dups) in groups(all, key: { key($0.name) }, id: \.id) {
            for dup in dups {
                for transaction in dup.outgoing ?? [] { transaction.account = keep }
                for transaction in dup.incoming ?? [] { transaction.toAccount = keep }
                if keep.initialBalance == 0 { keep.initialBalance = dup.initialBalance }
                keep.archived = keep.archived && dup.archived
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }

    private static func mergeTags(_ context: ModelContext) -> Int {
        let all: [LedgerTag] = fetch(context)
        var removed = 0
        for (keep, dups) in groups(all, key: { key($0.name) }, id: \.id) {
            for dup in dups {
                for transaction in dup.transactions ?? [] {
                    var tags = (transaction.tags ?? []).filter { $0.id != dup.id }
                    if !tags.contains(where: { $0.id == keep.id }) { tags.append(keep) }
                    transaction.tags = tags
                }
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }

    private static func mergeBudgets(_ context: ModelContext) -> Int {
        let all: [LedgerBudget] = fetch(context)
        var removed = 0
        for (_, dups) in groups(all, key: { $0.categoryID?.uuidString ?? "total" }, id: \.id) {
            dups.forEach(context.delete)
            removed += dups.count
        }
        return removed
    }

    private static func mergeRules(_ context: ModelContext) -> Int {
        let all: [ParseRule] = fetch(context)
        var removed = 0
        for (keep, dups) in groups(all, key: { key($0.keyword) }, id: \.id) {
            for dup in dups {
                keep.hitCount = max(keep.hitCount, dup.hitCount)
                if dup.updatedAt > keep.updatedAt {
                    keep.categoryID = dup.categoryID
                    keep.updatedAt = dup.updatedAt
                }
                context.delete(dup)
                removed += 1
            }
        }
        return removed
    }
}
