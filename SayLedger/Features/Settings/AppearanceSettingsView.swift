import SwiftUI

/// 外觀設定：切換風格、切換吉祥物、預覽 9 種情緒、匯出範本。
struct AppearanceSettingsView: View {
    @State var previewMood: MascotMood = .idle
    @State var exportedURL: URL?
    @State var exportError: String?

    var body: some View {
        @Bindable var appearance = AppearanceStore.shared
        List {
            Section {
                ForEach(appearance.themes) { theme in
                    Button {
                        withAnimation(.snappy) { appearance.themeID = theme.id }
                    } label: {
                        ThemeOptionRow(theme: theme, isSelected: theme.id == appearance.themeID)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(theme.id == appearance.themeID ? .isSelected : [])
                }
            } header: {
                Text("風格")
            } footer: {
                Text("風格只改變顏色與卡片樣式；淺色／深色仍跟隨「我的 → 外觀」設定。")
            }

            Section {
                mascotOption(
                    id: AppearanceStore.followTheme,
                    mascot: appearance.defaultMascot(for: appearance.currentTheme),
                    title: String(localized: "跟隨風格", bundle: .l10n),
                    subtitle: String(localized: "目前是\(appearance.defaultMascot(for: appearance.currentTheme).displayName)", bundle: .l10n),
                    selection: $appearance.mascotChoice
                )
                ForEach(appearance.mascots) { mascot in
                    mascotOption(
                        id: mascot.id,
                        mascot: mascot,
                        title: mascot.displayName,
                        subtitle: [mascot.displaySpecies, mascot.displayTagline].compactMap { $0 }.joined(separator: "・"),
                        selection: $appearance.mascotChoice
                    )
                }
            } header: {
                Text("吉祥物")
            }

            Section {
                VStack(spacing: 12) {
                    MascotView(mood: previewMood, size: 140)
                        .frame(maxWidth: .infinity)
                        .background(Circle().fill(Theme.mascotBackground).frame(width: 152, height: 152))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MascotMood.allCases) { mood in
                                Button(mood.displayName) { previewMood = mood }
                                    .buttonStyle(.bordered)
                                    .tint(mood == previewMood ? Theme.primary : Theme.muted)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("情緒預覽")
            }

            Section {
                Button("匯出目前風格為範本", systemImage: "square.and.arrow.up.on.square") { exportThemeTemplate() }
                Button("匯出目前吉祥物為範本", systemImage: "pawprint") { exportMascotTemplate() }
                if let exportedURL {
                    ShareLink(item: exportedURL) {
                        Label("分享 \(exportedURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                    }
                }
                if let exportError {
                    Text(exportError).foregroundStyle(Theme.expense)
                }
            } header: {
                Text("範本")
            } footer: {
                Text("範本會把所有參數展開成 JSON。改顏色或部件後，命名為 theme.<名稱>.json 或 mascot.<名稱>.json 放進專案的 SayLedger/Resources，就會出現在這裡。")
            }
        }
        .themedScreen()
        .navigationTitle("風格與吉祥物")
    }

    private func mascotOption(id: String, mascot: MascotSpec, title: String, subtitle: String,
                              selection: Binding<String>) -> some View {
        Button {
            withAnimation(.snappy) { selection.wrappedValue = id }
        } label: {
            HStack(spacing: 12) {
                MascotView(mood: id == selection.wrappedValue ? .happy : .idle, size: 52, mascot: mascot)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if id == selection.wrappedValue {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.primary)
                }
            }
            .contentShape(Rectangle())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(id == selection.wrappedValue ? .isSelected : [])
    }

    private func exportThemeTemplate() {
        let current = AppearanceStore.shared.currentTheme
        let copyName = String(localized: "\(current.name)（副本）", bundle: .l10n)
        let template = ThemeGenerator.template(from: current, id: "\(current.id)-copy", name: copyName)
        export(template, fileName: "theme.\(template.id).json")
    }

    private func exportMascotTemplate() {
        var template = AppearanceStore.shared.mascot
        template.id = "\(template.id)-copy"
        template.name = String(localized: "\(template.name)（副本）", bundle: .l10n)
        template.order = nil
        export(template, fileName: "mascot.\(template.id).json")
    }

    private func export<T: Encodable>(_ value: T, fileName: String) {
        do {
            let data = try AppearanceLoader.encodeTemplate(value)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            exportedURL = url
            exportError = nil
        } catch {
            exportError = String(localized: "匯出失敗：\(error.localizedDescription)", bundle: .l10n)
        }
    }
}

/// 風格選項：名稱、說明、色票。
struct ThemeOptionRow: View {
    let theme: ThemeSpec
    let isSelected: Bool

    var body: some View {
        let palettes = ThemeGenerator.resolve(theme)
        HStack(spacing: 12) {
            HStack(spacing: -6) {
                ForEach(Array([palettes.light.background, palettes.light.primary, palettes.light.card,
                               palettes.dark.background].enumerated()), id: \.offset) { _, color in
                    Circle()
                        .fill(Color(color.withAlpha(1)))
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.08)))
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.displayName).foregroundStyle(Theme.ink)
                if let summary = theme.displaySummary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.primary)
            }
        }
        .contentShape(Rectangle())
        .frame(minHeight: 44)
    }
}
