import Foundation

/// 依「換地點」把一句話切成多段：「在全家買咖啡45，再去全聯買衛生紙199」→ 兩段。
///
/// 切點是「然後／接著／再／又…」＋「去／到」。後半段的「去」換成「在」，
/// 讓既有的商家規則（在X買）可以直接抓到地點。
/// 切出來的段落抓不到商家時（「咖啡45然後去買麵包35」），併回前一段，不算新地點。
struct StoreSegmenter {
    let customAliases: [String: String]

    /// 一定要有承接詞，單獨的「去／到」不切（避免「吃到飽」之類被誤切）。
    private static let boundary = "[,、;。]?(?:(?:然後|接著|之後|再來|另外|順便)(?:再|又)?|再|又)(?:去|到)"

    /// 沒有承接詞、直接用逗號接下一個「在X買」：「在全家買咖啡45，在全聯買衛生紙199」。
    private static let commaBoundary = "[,、;。](?=在)"

    func split(_ text: String) -> [String] {
        let marker: Character = "\u{1F}"
        var marked = RegexHelper.replacing(Self.boundary, in: text) { _ in "\(marker)在" }
        marked = RegexHelper.replacing(Self.commaBoundary, in: marked) { _ in String(marker) }
        let pieces = marked.split(separator: marker).map(String.init)
        guard pieces.count >= 2 else { return [text] }

        let merchants = MerchantExtractor(customAliases: customAliases)
        var segments: [String] = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: CharacterSet(charactersIn: ",、;。 "))
            guard !trimmed.isEmpty else { continue }
            if segments.isEmpty || merchants.extract(from: trimmed).merchant != nil {
                segments.append(trimmed)
            } else {
                segments[segments.count - 1] += "," + trimmed
            }
        }
        return segments
    }
}
