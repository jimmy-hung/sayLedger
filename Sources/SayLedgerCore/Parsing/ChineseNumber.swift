import Foundation

/// 中文數字轉整數：一百八 → 180、三千五 → 3500、兩萬五 → 25000、一百零五 → 105。
public enum ChineseNumber {
    static let digits: [Character: Int] = [
        "零": 0, "〇": 0, "一": 1, "二": 2, "兩": 2, "三": 3,
        "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]
    static let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
    static let tenThousand: Character = "萬"
    static let allCharacters: Set<Character> = Set(digits.keys).union(units.keys).union([tenThousand])

    public static func parse(_ text: String) -> Int? {
        let chars = Array(text)
        guard !chars.isEmpty else { return nil }

        // 「五五」這種逐位唸法
        if chars.count > 1, chars.allSatisfy({ digits[$0] != nil }) {
            return Int(chars.compactMap { digits[$0].map(String.init) }.joined())
        }

        var total = 0
        var section = 0
        var number = 0
        var lastUnit = 0
        for char in chars {
            if let digit = digits[char] {
                number = digit
            } else if let unit = units[char] {
                section += (number == 0 ? 1 : number) * unit
                number = 0
                lastUnit = unit
            } else if char == tenThousand {
                section += number
                total += section * 10_000
                section = 0
                number = 0
                lastUnit = 10_000
            } else {
                return nil
            }
        }

        // 口語省略：「一百八」的「八」代表 80，「三千五」的「五」代表 500
        if number > 0, lastUnit >= 10, chars.count >= 2,
           digits[chars[chars.count - 1]] != nil,
           chars[chars.count - 2] != "零", chars[chars.count - 2] != "〇" {
            number *= lastUnit / 10
        }
        return total + section + number
    }

    /// 阿拉伯數字或中文數字皆可。
    static func number(from text: String) -> Int? {
        Int(text) ?? parse(text)
    }
}
