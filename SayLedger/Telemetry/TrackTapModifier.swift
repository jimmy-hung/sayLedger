import SwiftUI

extension View {
    /// 記錄按鈕點擊次數（`button_tap` 事件），不影響原本的動作。
    ///
    /// 用 `simultaneousGesture`，所以 Button、NavigationLink、Menu 都能直接加，原本的點擊照常觸發。
    /// - Parameters:
    ///   - button: 按鈕代號（英文 snake_case，例如 `add_item`），後台用它比較哪個功能常被使用。
    ///   - screen: 所在畫面（例如 `capture_review`）。
    func trackTap(_ button: String, screen: String) -> some View {
        simultaneousGesture(TapGesture().onEnded { Telemetry.tap(button, screen: screen) })
    }
}
