import SwiftUI

/// 畫出目前（或指定）吉祥物的某個情緒。動畫跟著「減少動態效果」設定自動停止。
struct MascotView: View {
    var mood: MascotMood = .idle
    var size: CGFloat = 120
    /// 指定角色（設定頁預覽用）；nil = 目前使用中的角色。
    var mascot: MascotSpec?

    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let spec = mascot ?? AppearanceStore.shared.mascot
        let rig = MascotRigRegistry.rig(named: spec.rig)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, canvasSize in
                rig.draw(spec, mood: mood, time: timeline.date.timeIntervalSinceReferenceDate,
                         animated: !reduceMotion, in: &context, size: canvasSize)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("\(spec.displayName)：\(mood.displayName)")
    }
}

/// 首頁的吉祥物卡片：點一下換一句話＋輕震動；連點 5 下轉一圈；長按直接開始語音記帳。
struct MascotGreetingCard: View {
    let baseMood: MascotMood
    let greeting: String

    @Environment(AppRouter.self) var router
    @State var tapCount = 0
    @State var bounce = false
    @State var spin = 0.0
    @State var recentTaps: [Date] = []

    var body: some View {
        let spec = AppearanceStore.shared.mascot
        let lines = spec.lines ?? []
        let current: MascotLine = tapCount == 0 || lines.isEmpty
            ? MascotLine(text: greeting, mood: baseMood)
            : lines[(tapCount - 1) % lines.count]

        HStack(spacing: 12) {
            MascotView(mood: current.mood, size: 96)
                .scaleEffect(bounce ? 1.08 : 1)
                .rotationEffect(.degrees(spin))
                .background(Circle().fill(Theme.mascotBackground).frame(width: 104, height: 104))

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.dynamic(current.text))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.bubble, in: RoundedRectangle(cornerRadius: 14))
                    .id(current.text)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .leading)))
                Text("點我聊天・長按直接說給\(spec.displayName)聽")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .onLongPressGesture(minimumDuration: 0.4) { router.isCapturing = true }
        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "直接說給\(spec.displayName)聽") { router.isCapturing = true }
    }

    private func tap() {
        withAnimation(.snappy) { tapCount += 1 }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.4)) { bounce = true }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6).delay(0.15)) { bounce = false }

        let now = Date.now
        recentTaps = recentTaps.filter { now.timeIntervalSince($0) < 2 } + [now]
        if recentTaps.count >= 5 {
            recentTaps = []
            withAnimation(.easeInOut(duration: 0.6)) { spin += 360 }
        }
    }
}

/// 跨畫面導覽狀態（例如從首頁長按吉祥物打開記帳面板）。
@Observable
final class AppRouter {
    var isCapturing = false
}
