import Foundation

/// 吉祥物的 9 種情緒，對應設計需求文件的狀態表。所有角色共用同一組情緒。
nonisolated enum MascotMood: String, CaseIterable, Codable, Sendable, Identifiable {
    case idle
    case listening
    case organizing
    case confused
    case happy
    case worried
    case crying
    case empty
    case sleeping

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .idle: String(localized: "待機", bundle: .l10n)
        case .listening: String(localized: "聆聽中", bundle: .l10n)
        case .organizing: String(localized: "整理中", bundle: .l10n)
        case .confused: String(localized: "疑惑", bundle: .l10n)
        case .happy: String(localized: "開心", bundle: .l10n)
        case .worried: String(localized: "擔心", bundle: .l10n)
        case .crying: String(localized: "大哭", bundle: .l10n)
        case .empty: String(localized: "招手", bundle: .l10n)
        case .sleeping: String(localized: "睡覺", bundle: .l10n)
        }
    }
}

nonisolated struct MascotLine: Codable, Sendable, Hashable {
    var text: String
    var mood: MascotMood
}

/// 一隻吉祥物的描述（mascot.<id>.json）。
///
/// `rig` 決定用哪一種繪製模板；目前內建 `critter`（參數化小動物），
/// 新角色多半只要換 `parts` 與 `colors` 參數。之後要接 Rive 或圖片序列，新增一種 rig 即可。
nonisolated struct MascotSpec: Codable, Sendable, Identifiable, Hashable {
    var schema: Int?
    var id: String
    var name: String
    var species: String
    var tagline: String?
    var order: Int?
    var rig: String?
    var parts: CritterParts
    var colors: CritterColors
    /// 首頁點擊時輪流說的話。
    var lines: [MascotLine]?
}

/// `critter` 模板的部件參數。每一種部件都是一個可選的形狀，
/// 新增形狀時在 CritterRig 加一個 case 即可，舊角色不受影響。
nonisolated struct CritterParts: Codable, Sendable, Hashable {
    nonisolated enum Build: String, Codable, Sendable {
        /// 大頭＋小身體（阿聽）
        case headAndBody
        /// 一整顆圓身體（叮叮、囤囤）
        case round
    }

    nonisolated enum Ears: String, Codable, Sendable {
        /// 又高又尖的大耳朵（耳廓狐）
        case tallPointed
        /// 小三角耳（小豬）
        case triangle
        /// 圓耳朵（倉鼠）
        case round
    }

    nonisolated enum Nose: String, Codable, Sendable {
        case dot
        case snout
        case small
    }

    nonisolated enum Tail: String, Codable, Sendable {
        /// 捲起來的大尾巴，畫在身體後面
        case curl
        /// 小豬的小尾巴，畫在身體左側後面
        case nub
        /// 倉鼠的小短尾，畫在身體前下方
        case stub
        case none
    }

    nonisolated enum Legs: String, Codable, Sendable {
        case feet
        case stubby
        case paws
    }

    nonisolated enum Extra: String, Codable, Sendable {
        case none
        /// 頭頂投幣孔＋金幣（撲滿）
        case coinSlot
        /// 鼓鼓的頰囊（倉鼠）
        case cheekPouches
    }

    var build: Build
    var ears: Ears
    var nose: Nose
    var tail: Tail
    var legs: Legs
    var extra: Extra
    /// 圓身體的垂直半徑（build = round）。
    var bodyRadiusY: Double?
    /// 有沒有白肚子。
    var belly: Bool?
    /// 臉部錨點（120×120 座標）：眼睛高度、兩眼與中線距離、嘴巴高度、腮紅位置。
    var eyeY: Double
    var eyeDX: Double
    var mouthY: Double
    var blushY: Double
    var blushDX: Double
}

nonisolated struct CritterColors: Codable, Sendable, Hashable {
    var body: String
    var bodyShade: String?
    var belly: String?
    var earInner: String?
    var feet: String?
    var cheek: String?
    var nose: String?
    var ink: String?
    var detail: String?
}

// MARK: - 顯示用（多語系）

extension MascotSpec {
    /// JSON 內容在字串目錄裡有翻譯就用翻譯，沒有就原樣顯示（使用者自製的角色）。
    var displayName: String { L10n.dynamic(name) }
    var displaySpecies: String { L10n.dynamic(species) }
    var displayTagline: String? { tagline.map(L10n.dynamic) }
}
