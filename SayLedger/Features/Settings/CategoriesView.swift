import SwiftData
import SwiftUI

struct CategoriesView: View {
    @Environment(LedgerStore.self) var store
    @Query(sort: \LedgerCategory.sortOrder) var allCategories: [LedgerCategory]
    @State var type: CategoryType = .expense
    @State var editing: LedgerCategory?
    @State var isAdding = false

    private var categories: [LedgerCategory] { allCategories.filter { $0.type == type } }

    var body: some View {
        List {
            Section {
                Picker("類型", selection: $type) {
                    ForEach(CategoryType.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                ForEach(categories) { category in
                    Button {
                        editing = category
                    } label: {
                        HStack(spacing: 12) {
                            CategoryBadge(icon: category.icon, colorHex: category.colorHex)
                            Text(category.name)
                            Spacer()
                            if category.archived { Text("已封存").font(.caption).foregroundStyle(.secondary) }
                        }
                        .opacity(category.archived ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                }
                .onMove(perform: move)
            } footer: {
                Text("按右上角「編輯」可拖曳排序。改名會同步到所有紀錄。")
            }
        }
        .navigationTitle("分類")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增", systemImage: "plus") { isAdding = true }
            }
        }
        .sheet(item: $editing) { category in
            CategoryEditView(category: category, type: category.type)
        }
        .sheet(isPresented: $isAdding) {
            CategoryEditView(category: nil, type: type)
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = categories
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, category) in ordered.enumerated() { category.sortOrder = index }
        store.persist()
    }
}

struct CategoryEditView: View {
    let category: LedgerCategory?
    let type: CategoryType
    @Environment(LedgerStore.self) var store
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var icon = "📦"
    @State var colorHex = Theme.palette[10]
    @State var archived = false
    @State var showsDelete = false

    private var mergeTargets: [LedgerCategory] {
        store.categories(type).filter { $0.id != category?.id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("圖示", text: $icon)
                            .frame(width: 56)
                            .multilineTextAlignment(.center)
                            .onChange(of: icon) { if icon.count > 1 { icon = String(icon.suffix(1)) } }
                        TextField("名稱", text: $name)
                    }
                } footer: {
                    Text("圖示可以輸入一個 emoji。")
                }
                Section { ColorPalettePicker(selection: $colorHex) }
                if category != nil {
                    Section {
                        Toggle("封存（不出現在選單，歷史紀錄保留）", isOn: $archived)
                        Button("刪除或合併到其他分類…", role: .destructive) { showsDelete = true }
                    }
                }
            }
            .navigationTitle(category == nil ? "新增分類" : "編輯分類")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("這個分類的紀錄要移到哪裡？", isPresented: $showsDelete, titleVisibility: .visible) {
                ForEach(mergeTargets) { target in
                    Button("合併到 \(target.label)") { delete(moveTo: target) }
                }
                if (category?.transactions ?? []).isEmpty {
                    Button("直接刪除", role: .destructive) { delete(moveTo: nil) }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let category else { return }
        name = category.name
        icon = category.icon
        colorHex = category.colorHex
        archived = category.archived
    }

    private func save() {
        let target: LedgerCategory
        if let category {
            target = category
        } else {
            let order = (store.categories(type, includeArchived: true).map(\.sortOrder).max() ?? 0) + 1
            target = LedgerCategory(name: name, type: type, icon: icon, colorHex: colorHex, sortOrder: order)
            store.context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.icon = icon.isEmpty ? "📦" : icon
        target.colorHex = colorHex
        target.archived = archived
        store.persist()
        dismiss()
    }

    private func delete(moveTo target: LedgerCategory?) {
        guard let category else { return }
        store.deleteCategory(category, moveTo: target)
        dismiss()
    }
}
