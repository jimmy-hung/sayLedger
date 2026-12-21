import SayLedgerCore
import SwiftUI

/// 全 App 的顏色與樣式入口。值來自目前選用的風格（AppearanceStore），
/// 切換風格後，讀到這些值的畫面會自動重畫（Observation 追蹤）。
enum Theme {
    static var style: ThemeStyle { AppearanceStore.shared.style }

    static var primary: Color { style.primary }
    static var onPrimary: Color { style.onPrimary }
    /// 連結、選取狀態等需要對比足夠的主色
    static var accent: Color { style.accent }
    static var income: Color { style.income }
    /// 錯誤、缺資料、超支（紅框、警告文字）
    static var expense: Color { style.danger }
    static var warning: Color { style.warning }
    static var success: Color { style.success }
    static var background: Color { style.background }
    static var card: Color { style.card }
    static var cardBorder: Color { style.cardBorder }
    static var ink: Color { style.ink }
    static var inkSecondary: Color { style.inkSecondary }
    static var muted: Color { style.muted }
    static var track: Color { style.track }
    static var bubble: Color { style.bubble }
    static var mascotBackground: Color { style.mascotBackground }
    static var separator: Color { style.separator }
    static var chart: [Color] { style.chart }
    static var cornerRadius: CGFloat { style.cornerRadius }

    /// 分類、帳戶的可選顏色（與風格無關）
    static let palette = [
        "#E5484D", "#F97316", "#F59E0B", "#16A34A", "#14B8A6",
        "#0EA5E9", "#3B82F6", "#6366F1", "#8B5CF6", "#EC4899", "#64748B"
    ]

    /// 金額顏色：收入用收入色，支出跟著文字色（設計稿的做法），轉帳用轉帳色。
    static func color(for kind: TransactionKind) -> Color {
        switch kind {
        case .income: income
        case .expense: ink
        case .transfer: style.transfer
        }
    }
}

extension Color {
    /// 支援 "#RRGGBB"；格式不對時回傳灰色。
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt32(cleaned, radix: 16) ?? 0x64748B
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

enum SettingsKey {
    static let monthStartDay = "monthStartDay"
    static let privacyMode = "privacyMode"
    static let appearance = "appearance"
    static let autoListen = "autoListen"
    static let silenceSeconds = "silenceSeconds"
    /// 「分析與錯誤回報」開關（預設開啟）。
    static let analyticsEnabled = "analyticsEnabled"
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: String(localized: "跟隨系統", bundle: .l10n)
        case .light: String(localized: "淺色", bundle: .l10n)
        case .dark: String(localized: "深色", bundle: .l10n)
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum Formatters {
    /// $1,234；帶正負號時為 +$1,234 / −$1,234。
    static func money(_ amount: Int, signed: Bool = false) -> String {
        let body = "$" + abs(amount).formatted(.number.grouping(.automatic))
        guard signed else { return amount < 0 ? "−" + body : body }
        if amount > 0 { return "+" + body }
        if amount < 0 { return "−" + body }
        return body
    }

    /// ≥1 萬縮寫成「1.2萬」，給空間有限的地方用。
    static func compactMoney(_ amount: Int) -> String {
        guard abs(amount) >= 10_000 else { return money(amount) }
        // 中文用「萬」；其他語言用該語言的縮寫（12K、1.2万…）
        if L10n.language == .traditionalChinese {
            let value = Double(amount) / 10_000
            return "$" + value.formatted(.number.precision(.fractionLength(0...1))) + "萬"
        }
        return "$" + amount.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(L10n.locale))
    }

    static func dayTitle(_ day: DayKey, today: DayKey, calendar: Calendar = .current) -> String {
        let date = day.date(calendar: calendar)
        let base = date.formatted(.dateTime.month(.defaultDigits).day().weekday(.abbreviated).locale(L10n.locale))
        if day == today { return String(localized: "今天・\(base)", bundle: .l10n) }
        if day == today.adding(days: -1, calendar: calendar) { return String(localized: "昨天・\(base)", bundle: .l10n) }
        return base
    }

    static func monthTitle(_ month: LedgerMonth) -> String {
        let date = DayKey(year: month.year, month: month.month, day: 1).date()
        return date.formatted(.dateTime.year().month(.wide).locale(L10n.locale))
    }
}
