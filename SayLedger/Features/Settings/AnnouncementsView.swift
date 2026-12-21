import SwiftUI

/// 一則公告。內容寫在 App 裡（跟著版本更新），文字透過字串目錄翻譯。
struct Announcement: Identifiable {
    let id: String
    let date: DateComponents
    let title: String
    let body: String
    let symbol: String
}

/// 公告清單。要發新公告：在 `all` 最前面加一筆，`id` 用不重複的字串（建議日期＋主題）。
/// 使用者打開公告頁後才算已讀；有未讀時「我的」分頁與設定列會顯示提示。
enum Announcements {
    static let lastSeenKey = "lastSeenAnnouncementID"

    static var all: [Announcement] {
        [
            Announcement(
                id: "2026-12-multilingual",
                date: DateComponents(year: 2026, month: 12, day: 21),
                title: String(localized: "多國語系上線", bundle: .l10n),
                body: String(
                    localized: """
                    介面現在支援繁體中文、English、Bahasa Melayu、日本語、한국어、ไทย、Filipino、Bahasa Indonesia，可以到「我的 › 語言」切換。

                    記帳解析（語音和打字）目前支援中文和英文，其他語言會陸續加入。使用其他語言的介面時，請先用英文記帳，例如「Coffee 45 at Starbucks with cash」。

                    語音辨識要聽中文還是英文，可以在「我的 › 語音 › 記帳語言」選擇；打字時會自動判斷。
                    """,
                    bundle: .l10n
                ),
                symbol: "globe"
            )
        ]
    }

    static var latestID: String? { all.first?.id }

    static func hasUnread(lastSeen: String) -> Bool {
        guard let latestID else { return false }
        return latestID != lastSeen
    }
}

struct AnnouncementsView: View {
    @AppStorage(Announcements.lastSeenKey) var lastSeen = ""

    var body: some View {
        List(Announcements.all) { item in
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text(verbatim: item.title).font(.headline)
                } icon: {
                    Image(systemName: item.symbol).foregroundStyle(Theme.primary)
                }
                if let date = Calendar.current.date(from: item.date) {
                    Text(date, format: .dateTime.year().month().day())
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Text(verbatim: item.body)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
        }
        .themedScreen()
        .navigationTitle("公告")
        .onAppear {
            if let latest = Announcements.latestID { lastSeen = latest }
            Telemetry.screen("announcements")
        }
    }
}
