import SwiftUI
import UIKit

/// 與執行緒無關的顏色值（0～1），用來做色彩運算與 JSON 轉換。
nonisolated struct RGBA: Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)

    /// 支援 "#RRGGBB" 與 "#RRGGBBAA"。
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6 || cleaned.count == 8, let value = UInt64(cleaned, radix: 16) else { return nil }
        if cleaned.count == 8 {
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        } else {
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        }
    }

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    var hex: String {
        let parts = [r, g, b].map { Int(($0 * 255).rounded()).clamped(0, 255) }
        let base = String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
        guard a < 0.999 else { return base }
        return base + String(format: "%02X", Int((a * 255).rounded()).clamped(0, 255))
    }

    // MARK: - HSL

    static func hsl(_ hue: Double, _ saturation: Double, _ lightness: Double, alpha: Double = 1) -> RGBA {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360
        let s = saturation.clamped(0, 1)
        let l = lightness.clamped(0, 1)
        guard s > 0 else { return RGBA(r: l, g: l, b: l, a: alpha) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return RGBA(r: channel(h + 1 / 3), g: channel(h), b: channel(h - 1 / 3), a: alpha)
    }

    var hue: Double { hslComponents.hue }
    var saturation: Double { hslComponents.saturation }
    var lightness: Double { hslComponents.lightness }

    var hslComponents: (hue: Double, saturation: Double, lightness: Double) {
        let maxValue = max(r, g, b)
        let minValue = min(r, g, b)
        let l = (maxValue + minValue) / 2
        guard maxValue != minValue else { return (0, 0, l) }
        let d = maxValue - minValue
        let s = l > 0.5 ? d / (2 - maxValue - minValue) : d / (maxValue + minValue)
        var h: Double
        if maxValue == r {
            h = (g - b) / d + (g < b ? 6 : 0)
        } else if maxValue == g {
            h = (b - r) / d + 2
        } else {
            h = (r - g) / d + 4
        }
        h *= 60
        return (h, s, l)
    }

    // MARK: - 運算

    /// 往 `other` 混合 `amount`（0 = 自己、1 = other）。
    func mixed(with other: RGBA, amount: Double) -> RGBA {
        let t = amount.clamped(0, 1)
        return RGBA(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t, a: a + (other.a - a) * t)
    }

    func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r: r, g: g, b: b, a: alpha)
    }

    func withLightness(_ value: Double) -> RGBA {
        let parts = hslComponents
        return .hsl(parts.hue, parts.saturation, value, alpha: a)
    }

    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG 對比值。
    func contrast(with other: RGBA) -> Double {
        let high = max(luminance, other.luminance)
        let low = min(luminance, other.luminance)
        return (high + 0.05) / (low + 0.05)
    }

    /// 調整亮度直到在背景上達到指定對比（文字顏色用）。
    func ensuringContrast(_ ratio: Double, on background: RGBA) -> RGBA {
        var color = self
        let darken = background.luminance > 0.4
        var step = 0
        while color.contrast(with: background) < ratio, step < 40 {
            color = color.withLightness(color.lightness + (darken ? -0.02 : 0.02))
            step += 1
        }
        return color
    }

    var uiColor: UIColor {
        UIColor(red: r, green: g, blue: b, alpha: a)
    }
}

nonisolated enum DynamicColor {
    /// 依淺色／深色模式切換的 UIColor。刻意放在 nonisolated 環境建立，
    /// 因為系統可能在背景執行緒呼叫 dynamic provider。
    static func make(light: RGBA, dark: RGBA) -> UIColor {
        UIColor { traits in (traits.userInterfaceStyle == .dark ? dark : light).uiColor }
    }
}

extension Color {
    init(light: RGBA, dark: RGBA) {
        self.init(uiColor: DynamicColor.make(light: light, dark: dark))
    }

    init(_ rgba: RGBA) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }
}

extension Comparable {
    nonisolated func clamped(_ lower: Self, _ upper: Self) -> Self {
        min(max(self, lower), upper)
    }
}
