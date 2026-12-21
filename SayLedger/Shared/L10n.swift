import Foundation
import SayLedgerCore
import SwiftUI

/// App 支援的介面語言。`rawValue` 就是 `.lproj` 資料夾名稱。
nonisolated enum AppLanguage: String, CaseIterable, Identifiable {
    case traditionalChinese = "zh-Hant"
    case english = "en"
    case malay = "ms"
    case japanese = "ja"
    case korean = "ko"
    case thai = "th"
    case filipino = "fil"
    case indonesian = "id"

    var id: String { rawValue }

    /// 選單上用該語言自己的名稱顯示，不翻譯（使用者看不懂目前語言時也找得到）。
    var nativeName: String {
        switch self {
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .malay: "Bahasa Melayu"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .thai: "ไทย"
        case .filipino: "Filipino"
        case .indonesian: "Bahasa Indonesia"
        }
    }

    /// 日期、數字格式用的地區。中文固定台灣格式。
    var locale: Locale {
        switch self {
        case .traditionalChinese: Locale(identifier: "zh_Hant_TW")
        default: Locale(identifier: rawValue)
        }
    }

    /// 記帳解析預設語言：中文介面用中文，其他介面先用英文（目前只支援這兩種）。
    var defaultParsingLanguage: ParsingLanguage {
        self == .traditionalChinese ? .chinese : .english
    }

    /// 依系統偏好語言挑一個支援的語言；都不支援就用英文。
    static func preferredBySystem(_ preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in preferred {
            let lower = identifier.lowercased()
            if lower.hasPrefix("zh") { return .traditionalChinese }
            if lower.hasPrefix("tl") || lower.hasPrefix("fil") { return .filipino }
            if lower.hasPrefix("in") || lower.hasPrefix("id") { return .indonesian }
            let code = String(lower.prefix(2))
            if let match = AppLanguage.allCases.first(where: { $0.rawValue == code }) { return match }
        }
        return .english
    }
}

/// 記帳解析（語音＋打字）用的語言。
nonisolated enum ParsingLanguage: String, CaseIterable, Identifiable {
    case chinese = "zh"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chinese: "中文"
        case .english: "English"
        }
    }

    /// 語音辨識的地區。
    var speechLocaleIdentifier: String {
        switch self {
        case .chinese: "zh-TW"
        case .english: "en-US"
        }
    }

    var parserLanguage: RuleParser.Language {
        switch self {
        case .chinese: .chinese
        case .english: .english
        }
    }
}

/// 語系存取點。
///
/// App 內即時切換的做法：
/// - SwiftUI 的 `Text("…")` 這類字面字串，依環境的 `\.locale` 查翻譯（RootView 設定）
/// - 程式裡組出來的字串用 `String(localized: "…", bundle: .l10n)`，直接到選定語言的 `.lproj` 查，
///   不受系統語言影響
/// - 切換時 RootView 用 `.id(language)` 重建整個畫面
nonisolated enum L10n {
    static let storageKey = "appLanguage"
    static let parsingStorageKey = "parsingLanguage"

    static var language: AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: storageKey), let language = AppLanguage(rawValue: raw) {
            return language
        }
        return AppLanguage.preferredBySystem()
    }

    static var locale: Locale { language.locale }

    /// 記帳解析語言：使用者沒選過時跟著介面語言。
    static var parsingLanguage: ParsingLanguage {
        if let raw = UserDefaults.standard.string(forKey: parsingStorageKey), let value = ParsingLanguage(rawValue: raw) {
            return value
        }
        return language.defaultParsingLanguage
    }

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var bundleCache: [AppLanguage: Bundle] = [:]

    /// 目前語言的 `.lproj` bundle；找不到時退回主 bundle。
    static var bundle: Bundle {
        let language = language
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = bundleCache[language] { return cached }
        let resolved = Bundle.main.path(forResource: language.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        bundleCache[language] = resolved
        return resolved
    }

    /// 執行期才知道內容的文字（主題、角色 JSON 裡的台詞）。沒有翻譯時原樣顯示。
    static func dynamic(_ text: String) -> String {
        bundle.localizedString(forKey: text, value: text, table: nil)
    }
}

nonisolated extension Bundle {
    /// 目前 App 語言的 bundle，給 `String(localized:bundle:)` 用。
    static var l10n: Bundle { L10n.bundle }
}
