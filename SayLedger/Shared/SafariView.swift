import SafariServices
import SwiftUI

/// 在 App 內開啟網頁（SFSafariViewController），看完按「完成」就回到 App。
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
