import Foundation

/// 疑似錯字。App 會先跳出詢問，使用者確認後才套用，不會自動改。
public struct TypoSuspect: Sendable, Equatable, Identifiable {
    public let original: String
    public let suggestion: String

    public var id: String { original }

    public init(original: String, suggestion: String) {
        self.original = original
        self.suggestion = suggestion
    }
}

public enum TypoDetector {
    /// 找出句子裡疑似的注音選字錯誤（例如「賣了」→「買了」）。
    public static func suspects(in text: String) -> [TypoSuspect] {
        BuiltinVocabulary.typoSuggestions
            .filter { text.contains($0.original) }
            .map { TypoSuspect(original: $0.original, suggestion: $0.suggestion) }
    }

    /// 套用使用者確認過的修正。
    public static func apply(_ suspects: [TypoSuspect], to text: String) -> String {
        suspects.reduce(text) { $0.replacingOccurrences(of: $1.original, with: $1.suggestion) }
    }
}
