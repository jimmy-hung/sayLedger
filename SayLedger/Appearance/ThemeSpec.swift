import SwiftUI

// MARK: - JSON 描述（theme.<id>.json）

/// 一組風格的描述。最少只要 `id`、`name`、`seed.primary`，其餘由產生器推算；
/// `light` / `dark` 裡寫了的欄位會覆蓋推算值（範本＋參數）。
nonisolated struct ThemeSpec: Codable, Sendable, Identifiable, Hashable {
    nonisolated enum Surface: String, Codable, Sendable {
        /// 實色卡片
        case solid
        /// 半透明毛玻璃卡片（開啟「降低透明度」時自動改用實色）
        case glass
    }

    nonisolated enum Decoration: String, Codable, Sendable {
        case none
        /// 背景漂浮的圓形色塊
        case blobs
    }

    nonisolated enum FontStyle: String, Codable, Sendable {
        case rounded
        case standard
        case serif
    }

    var schema: Int?
    var id: String
    var name: String
    var summary: String?
    var order: Int?
    /// 這個風格預設搭配的吉祥物 id。
    var defaultMascot: String?
    var surface: Surface?
    var decoration: Decoration?
    var cornerRadius: Double?
    var font: FontStyle?
    var seed: ThemeSeed
    var light: ThemePalette?
    var dark: ThemePalette?
}

/// 產生器的參數：換主色就能得到一整套淺色＋深色配色。
nonisolated struct ThemeSeed: Codable, Sendable, Hashable {
    var primary: String
    var background: String?
    var darkBackground: String?
    /// 背景裝飾色塊用的顏色（decoration = blobs 時）。
    var blobs: [String]?
}

/// 配色欄位。全部 optional：沒寫的由產生器推算。
nonisolated struct ThemePalette: Codable, Sendable, Hashable {
    var background: String?
    var card: String?
    var cardBorder: String?
    var ink: String?
    var inkSecondary: String?
    var muted: String?
    var accent: String?
    var primary: String?
    var onPrimary: String?
    var income: String?
    var transfer: String?
    var danger: String?
    var warning: String?
    var success: String?
    var track: String?
    var bubble: String?
    var mascotBackground: String?
    var separator: String?
    var chart: [String]?
}

// MARK: - 推算後的完整配色

nonisolated struct ResolvedPalette: Sendable, Hashable {
    var background: RGBA
    var card: RGBA
    var cardBorder: RGBA
    var ink: RGBA
    var inkSecondary: RGBA
    var muted: RGBA
    var accent: RGBA
    var primary: RGBA
    var onPrimary: RGBA
    var income: RGBA
    var transfer: RGBA
    var danger: RGBA
    var warning: RGBA
    var success: RGBA
    var track: RGBA
    var bubble: RGBA
    var mascotBackground: RGBA
    var separator: RGBA
    var chart: [RGBA]

    /// 把 JSON 裡有寫的欄位蓋上去。
    func applying(_ overrides: ThemePalette?) -> ResolvedPalette {
        guard let overrides else { return self }
        func pick(_ value: String?, _ fallback: RGBA) -> RGBA { value.flatMap(RGBA.init(hex:)) ?? fallback }
        var result = self
        result.background = pick(overrides.background, background)
        result.card = pick(overrides.card, card)
        result.cardBorder = pick(overrides.cardBorder, cardBorder)
        result.ink = pick(overrides.ink, ink)
        result.inkSecondary = pick(overrides.inkSecondary, inkSecondary)
        result.muted = pick(overrides.muted, muted)
        result.accent = pick(overrides.accent, accent)
        result.primary = pick(overrides.primary, primary)
        result.onPrimary = pick(overrides.onPrimary, onPrimary)
        result.income = pick(overrides.income, income)
        result.transfer = pick(overrides.transfer, transfer)
        result.danger = pick(overrides.danger, danger)
        result.warning = pick(overrides.warning, warning)
        result.success = pick(overrides.success, success)
        result.track = pick(overrides.track, track)
        result.bubble = pick(overrides.bubble, bubble)
        result.mascotBackground = pick(overrides.mascotBackground, mascotBackground)
        result.separator = pick(overrides.separator, separator)
        if let chart = overrides.chart?.compactMap(RGBA.init(hex:)), !chart.isEmpty {
            result.chart = chart
        }
        return result
    }

    /// 轉回 JSON 欄位（匯出範本用）。
    var asPalette: ThemePalette {
        ThemePalette(
            background: background.hex, card: card.hex, cardBorder: cardBorder.hex, ink: ink.hex,
            inkSecondary: inkSecondary.hex, muted: muted.hex, accent: accent.hex, primary: primary.hex,
            onPrimary: onPrimary.hex, income: income.hex, transfer: transfer.hex, danger: danger.hex,
            warning: warning.hex, success: success.hex, track: track.hex, bubble: bubble.hex,
            mascotBackground: mascotBackground.hex, separator: separator.hex, chart: chart.map(\.hex)
        )
    }
}

// MARK: - 產生器

/// 從一個主色推算整套配色。規則刻意簡單、可預測：
/// 色相跟著主色走，文字色自動調到對比 ≥ 4.5（WCAG AA）。
nonisolated enum ThemeGenerator {
    static func resolve(_ spec: ThemeSpec) -> (light: ResolvedPalette, dark: ResolvedPalette) {
        let primary = RGBA(hex: spec.seed.primary) ?? RGBA(r: 0.23, g: 0.51, b: 0.96)
        let glass = spec.surface == .glass
        let light = lightPalette(primary: primary, background: spec.seed.background.flatMap(RGBA.init(hex:)), glass: glass)
        let dark = darkPalette(primary: primary, background: spec.seed.darkBackground.flatMap(RGBA.init(hex:)), glass: glass)
        return (light.applying(spec.light), dark.applying(spec.dark))
    }

    static func lightPalette(primary: RGBA, background: RGBA?, glass: Bool) -> ResolvedPalette {
        let hue = primary.hue
        let bg = background ?? primary.mixed(with: .white, amount: 0.94)
        let ink = RGBA.hsl(hue, 0.45, 0.12)
        return ResolvedPalette(
            background: bg,
            card: glass ? RGBA.white.withAlpha(0.62) : .white,
            cardBorder: glass ? RGBA.white.withAlpha(0.95) : RGBA.white.withAlpha(0),
            ink: ink,
            inkSecondary: RGBA.hsl(hue, 0.2, 0.32).ensuringContrast(4.5, on: bg),
            muted: RGBA.hsl(hue, 0.15, 0.42).ensuringContrast(4.5, on: bg),
            accent: primary.ensuringContrast(4.5, on: bg),
            primary: primary,
            onPrimary: primary.contrast(with: .white) >= 3 ? .white : ink,
            income: RGBA(hex: "#0B7F62") ?? .black,
            transfer: RGBA(hex: "#5B5BD6") ?? .black,
            danger: RGBA(hex: "#D93A2B") ?? .black,
            warning: RGBA(hex: "#F2A900") ?? .black,
            success: RGBA(hex: "#2DBE8C") ?? .black,
            track: primary.mixed(with: bg, amount: 0.85),
            bubble: primary.mixed(with: .white, amount: 0.88),
            mascotBackground: primary.mixed(with: .white, amount: 0.85),
            separator: ink.withAlpha(0.07),
            chart: [primary, RGBA(hex: "#2DBE8C") ?? primary, RGBA.hsl(hue + 120, 0.7, 0.7), RGBA(hex: "#FFC83D") ?? primary]
        )
    }

    static func darkPalette(primary: RGBA, background: RGBA?, glass: Bool) -> ResolvedPalette {
        let hue = primary.hue
        let bg = background ?? RGBA.hsl(hue, 0.25, 0.08)
        let lifted = primary.withLightness(max(primary.lightness, 0.68))
        let ink = RGBA.hsl(hue, 0.6, 0.95)
        return ResolvedPalette(
            background: bg,
            card: glass ? RGBA.white.withAlpha(0.08) : RGBA.hsl(hue, 0.2, 0.14),
            cardBorder: glass ? RGBA.white.withAlpha(0.14) : RGBA.white.withAlpha(0),
            ink: ink,
            inkSecondary: RGBA.hsl(hue, 0.3, 0.8),
            muted: RGBA.hsl(hue, 0.2, 0.68).ensuringContrast(4.5, on: bg),
            accent: lifted.withLightness(0.76),
            primary: lifted,
            onPrimary: bg,
            income: RGBA(hex: "#4FD1A5") ?? .white,
            transfer: RGBA(hex: "#A9A6FF") ?? .white,
            danger: RGBA(hex: "#FF7A6B") ?? .white,
            warning: RGBA(hex: "#FFD166") ?? .white,
            success: RGBA(hex: "#3DD69F") ?? .white,
            track: RGBA.hsl(hue, 0.15, 0.22),
            bubble: RGBA.hsl(hue, 0.2, 0.18),
            mascotBackground: RGBA.hsl(hue, 0.25, 0.2),
            separator: RGBA.white.withAlpha(0.08),
            chart: [lifted, RGBA(hex: "#3DD69F") ?? lifted, RGBA.hsl(hue + 120, 0.7, 0.75), RGBA(hex: "#FFD166") ?? lifted]
        )
    }

    /// 匯出成「已填好所有參數」的範本，改數值後放回 App 就是新風格。
    static func template(from spec: ThemeSpec, id: String, name: String) -> ThemeSpec {
        let resolved = resolve(spec)
        var copy = spec
        copy.id = id
        copy.name = name
        copy.order = nil
        copy.light = resolved.light.asPalette
        copy.dark = resolved.dark.asPalette
        return copy
    }
}

// MARK: - 給畫面用的樣式

/// 已轉成 SwiftUI Color（自動切換淺色／深色）的風格。
struct ThemeStyle {
    let spec: ThemeSpec
    let light: ResolvedPalette
    let dark: ResolvedPalette

    let background: Color
    let card: Color
    let cardBorder: Color
    let ink: Color
    let inkSecondary: Color
    let muted: Color
    let accent: Color
    let primary: Color
    let onPrimary: Color
    let income: Color
    let transfer: Color
    let danger: Color
    let warning: Color
    let success: Color
    let track: Color
    let bubble: Color
    let mascotBackground: Color
    let separator: Color
    let chart: [Color]
    let blobs: [Color]

    init(spec: ThemeSpec) {
        let palettes = ThemeGenerator.resolve(spec)
        let (l, d) = (palettes.light, palettes.dark)
        self.spec = spec
        self.light = l
        self.dark = d
        background = Color(light: l.background, dark: d.background)
        card = Color(light: l.card, dark: d.card)
        cardBorder = Color(light: l.cardBorder, dark: d.cardBorder)
        ink = Color(light: l.ink, dark: d.ink)
        inkSecondary = Color(light: l.inkSecondary, dark: d.inkSecondary)
        muted = Color(light: l.muted, dark: d.muted)
        accent = Color(light: l.accent, dark: d.accent)
        primary = Color(light: l.primary, dark: d.primary)
        onPrimary = Color(light: l.onPrimary, dark: d.onPrimary)
        income = Color(light: l.income, dark: d.income)
        transfer = Color(light: l.transfer, dark: d.transfer)
        danger = Color(light: l.danger, dark: d.danger)
        warning = Color(light: l.warning, dark: d.warning)
        success = Color(light: l.success, dark: d.success)
        track = Color(light: l.track, dark: d.track)
        bubble = Color(light: l.bubble, dark: d.bubble)
        mascotBackground = Color(light: l.mascotBackground, dark: d.mascotBackground)
        separator = Color(light: l.separator, dark: d.separator)
        chart = zip(l.chart, d.chart).map { Color(light: $0.0, dark: $0.1) }
        let blobColors = (spec.seed.blobs ?? []).compactMap(RGBA.init(hex:))
        blobs = blobColors.map { Color(light: $0, dark: $0.withAlpha(0.18)) }
    }

    var isGlass: Bool { spec.surface == .glass }
    var hasBlobs: Bool { spec.decoration == .blobs }
    var cornerRadius: CGFloat { CGFloat(spec.cornerRadius ?? 20) }

    var fontDesign: Font.Design {
        switch spec.font ?? .rounded {
        case .rounded: .rounded
        case .standard: .default
        case .serif: .serif
        }
    }
}

// MARK: - 顯示用（多語系）

extension ThemeSpec {
    var displayName: String { L10n.dynamic(name) }
    var displaySummary: String? { summary.map(L10n.dynamic) }
}
