import Foundation

public enum TextNormalizer {
    /// 全形英數符號轉半形（全形逗號會變成半形逗號）。
    public static func toHalfWidth(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0xFF01...0xFF5E).contains(scalar.value), let half = Unicode.Scalar(scalar.value - 0xFEE0) {
                scalars.append(half)
            } else if scalar.value == 0x3000 {
                scalars.append(" ")
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// 解析前的正規化：
    /// 1. 先移除「半形」千分位（1,299 → 1299），必須在全形轉半形之前做，
    ///    否則「電池40，100元」的全形逗號會被誤判成千分位。
    /// 2. 全形轉半形。
    /// 3. 去掉中文之間的空白，保留英文單字間的空白（LINE Pay）。
    static func normalizeForParsing(_ text: String) -> String {
        var result = RegexHelper.replacing("(?<=[0-9]),(?=[0-9]{3}(?![0-9]))", in: text) { _ in "" }
        result = toHalfWidth(result)
        result = RegexHelper.replacing("\\s+", in: result) { _ in " " }
        result = result.trimmingCharacters(in: .whitespaces)
        result = RegexHelper.replacing("(?<=[^A-Za-z]) | (?=[^A-Za-z])", in: result) { _ in "" }
        // 4. 去掉金額前的貨幣符號（$95、NT$95、NTD 95、TWD 95），否則「花了$95」抓不到總額、「$」還會殘留在品名
        result = RegexHelper.replacing("(?i)(?:NT\\$|NTD|TWD|\\$)(?=[0-9])", in: result) { _ in "" }
        return result
    }

    /// 搜尋用的比對鍵：全半形等同、英文不分大小寫、忽略空白。
    public static func searchKey(_ text: String) -> String {
        toHalfWidth(text).lowercased().replacingOccurrences(of: " ", with: "")
    }
}
