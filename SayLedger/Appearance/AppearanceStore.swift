import Foundation
import SwiftUI

/// 從 App bundle 讀取所有風格與吉祥物。
///
/// 規則：bundle 裡檔名以 `theme.` 開頭的 JSON 是風格、`mascot.` 開頭的是吉祥物。
/// 新增一個 JSON 檔放進 `SayLedger/Resources/`，不用改任何程式碼就會出現在設定裡。
nonisolated enum AppearanceLoader {
    static func loadBundled(bundle: Bundle = .main) -> (themes: [ThemeSpec], mascots: [MascotSpec]) {
        let urls = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let decoder = JSONDecoder()
        var themes: [ThemeSpec] = []
        var mascots: [MascotSpec] = []
        for url in urls {
            let name = url.lastPathComponent
            guard let data = try? Data(contentsOf: url) else { continue }
            if name.hasPrefix("theme.") {
                if let theme = try? decoder.decode(ThemeSpec.self, from: data) { themes.append(theme) }
            } else if name.hasPrefix("mascot.") {
                if let mascot = try? decoder.decode(MascotSpec.self, from: data) { mascots.append(mascot) }
            }
        }
        themes.sort { ($0.order ?? 999, $0.name) < ($1.order ?? 999, $1.name) }
        mascots.sort { ($0.order ?? 999, $0.name) < ($1.order ?? 999, $1.name) }
        return (themes, mascots)
    }

    static func encodeTemplate<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

/// 目前使用中的風格與吉祥物（全 App 共用，切換後所有畫面即時更新）。
@Observable
final class AppearanceStore {
    static let shared = AppearanceStore()
    /// 吉祥物選項：跟隨風格的預設角色。
    static let followTheme = "auto"

    private enum Keys {
        static let theme = "appearance.themeID"
        static let mascot = "appearance.mascotID"
    }

    private(set) var themes: [ThemeSpec]
    private(set) var mascots: [MascotSpec]
    private(set) var style: ThemeStyle
    private(set) var mascot: MascotSpec

    var themeID: String {
        didSet {
            UserDefaults.standard.set(themeID, forKey: Keys.theme)
            refresh()
        }
    }

    /// `auto` 或某隻吉祥物的 id。
    var mascotChoice: String {
        didSet {
            UserDefaults.standard.set(mascotChoice, forKey: Keys.mascot)
            refresh()
        }
    }

    private init() {
        let loaded = AppearanceLoader.loadBundled()
        let themes = loaded.themes.isEmpty ? [BuiltinAppearance.fallbackTheme] : loaded.themes
        let mascots = loaded.mascots.isEmpty ? [BuiltinAppearance.fallbackMascot] : loaded.mascots
        let savedTheme = UserDefaults.standard.string(forKey: Keys.theme) ?? themes[0].id
        let savedMascot = UserDefaults.standard.string(forKey: Keys.mascot) ?? Self.followTheme
        let theme = themes.first { $0.id == savedTheme } ?? themes[0]

        self.themes = themes
        self.mascots = mascots
        self.themeID = theme.id
        self.mascotChoice = savedMascot
        self.style = ThemeStyle(spec: theme)
        self.mascot = Self.resolveMascot(choice: savedMascot, theme: theme, mascots: mascots)
    }

    var currentTheme: ThemeSpec { style.spec }

    /// 這個風格預設搭配的吉祥物。
    func defaultMascot(for theme: ThemeSpec) -> MascotSpec {
        Self.resolveMascot(choice: Self.followTheme, theme: theme, mascots: mascots)
    }

    private func refresh() {
        let theme = themes.first { $0.id == themeID } ?? themes[0]
        if theme.id != style.spec.id { style = ThemeStyle(spec: theme) }
        mascot = Self.resolveMascot(choice: mascotChoice, theme: theme, mascots: mascots)
    }

    private static func resolveMascot(choice: String, theme: ThemeSpec, mascots: [MascotSpec]) -> MascotSpec {
        if choice != followTheme, let chosen = mascots.first(where: { $0.id == choice }) { return chosen }
        if let preferred = theme.defaultMascot, let match = mascots.first(where: { $0.id == preferred }) { return match }
        return mascots[0]
    }
}

/// bundle 裡找不到任何 JSON 時的保底，App 不會因為缺檔而壞掉。
enum BuiltinAppearance {
    static let fallbackTheme = ThemeSpec(
        schema: 1, id: "fallback", name: "預設", summary: nil, order: 0, defaultMascot: "ating",
        surface: .solid, decoration: ThemeSpec.Decoration.none, cornerRadius: 20, font: .rounded,
        seed: ThemeSeed(primary: "#FF8A3D", background: "#FFF8EF", darkBackground: nil, blobs: nil),
        light: nil, dark: nil
    )

    static let fallbackMascot = MascotSpec(
        schema: 1, id: "ating", name: "阿聽", species: "耳廓狐", tagline: nil, order: 0, rig: "critter",
        parts: CritterParts(
            build: .headAndBody, ears: .tallPointed, nose: .dot, tail: .curl, legs: .feet, extra: .none,
            bodyRadiusY: nil, belly: true, eyeY: 64, eyeDX: 12, mouthY: 76, blushY: 74, blushDX: 19
        ),
        colors: CritterColors(
            body: "#F6A452", bodyShade: "#F29A48", belly: "#FFF1DE", earInner: "#FFCFA8", feet: "#E58A3A",
            cheek: "#FF8C7A", nose: "#3A2416", ink: "#3A2416", detail: nil
        ),
        lines: [MascotLine(text: "今天也要記帳喔！", mood: .idle)]
    )
}
