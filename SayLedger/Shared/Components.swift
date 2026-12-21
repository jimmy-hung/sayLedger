import SayLedgerCore
import SwiftUI

/// 金額顯示。隱私模式開啟時一律遮蔽。
struct MoneyText: View {
    let amount: Int
    var kind: TransactionKind?
    var signed = false
    var compact = false

    @AppStorage(SettingsKey.privacyMode) var privacyMode = false

    var body: some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(kind.map(Theme.color(for:)) ?? Theme.ink)
            .accessibilityLabel(privacyMode ? String(localized: "金額已隱藏", bundle: .l10n) : text)
    }

    private var text: String {
        if privacyMode { return "$ ••••" }
        let value: Int
        if signed, let kind {
            value = kind == .expense ? -amount : amount
        } else {
            value = amount
        }
        return compact ? Formatters.compactMoney(value) : Formatters.money(value, signed: signed && kind != .transfer)
    }
}

/// 分類圖示圓點。
struct CategoryBadge: View {
    let icon: String
    let colorHex: String
    var size: CGFloat = 36

    var body: some View {
        Text(icon)
            .font(.system(size: size * 0.5))
            .frame(width: size, height: size)
            .background(Color(hex: colorHex).opacity(0.18), in: Circle())
            .accessibilityHidden(true)
    }
}

/// 月份切換列。
struct MonthSwitcher: View {
    @Binding var month: LedgerMonth
    let startDay: Int

    var body: some View {
        HStack {
            Button {
                month = month.adding(months: -1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("上個月")

            Spacer()
            VStack(spacing: 2) {
                Text(Formatters.monthTitle(month)).font(.headline)
                if startDay != 1 {
                    let range = PeriodCalculator.range(for: month, startDay: startDay)
                    Text("\(range.lowerBound.month)/\(range.lowerBound.day)～\(range.upperBound.month)/\(range.upperBound.day)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()

            Button {
                month = month.adding(months: 1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .accessibilityLabel("下個月")
        }
    }
}

/// 卡片容器。實色或毛玻璃由風格決定；開啟「降低透明度」時毛玻璃改用實色。
struct Card<Content: View>: View {
    let title: String?
    let content: Content

    @Environment(\.accessibilityReduceTransparency) var reduceTransparency

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedSurface(cornerRadius: Theme.cornerRadius, reduceTransparency: reduceTransparency)
    }
}

extension View {
    /// 依風格畫卡片底：實色＋細邊，或毛玻璃。
    @ViewBuilder
    func themedSurface(cornerRadius: CGFloat, reduceTransparency: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if Theme.style.isGlass, !reduceTransparency {
            self
                .glassEffect(.regular.tint(Theme.card), in: shape)
                .overlay(shape.strokeBorder(Theme.cardBorder, lineWidth: 1))
        } else {
            self
                .background(Theme.style.isGlass ? Theme.background.mix(with: .white, by: 0.6) : Theme.card, in: shape)
                .overlay(shape.strokeBorder(Theme.cardBorder, lineWidth: Theme.style.isGlass ? 1 : 0))
        }
    }

    /// 整個畫面的背景（含風格的裝飾色塊），List / Form 會隱藏系統底色。
    func themedScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(ThemedBackground())
    }
}

/// 風格背景：底色＋（汽水玻璃）漂浮色塊。
struct ThemedBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            if Theme.style.hasBlobs {
                GeometryReader { proxy in
                    let blobs = Theme.style.blobs
                    ForEach(Array(blobs.enumerated()), id: \.offset) { index, color in
                        Circle()
                            .fill(color)
                            .frame(width: proxy.size.width * 0.8)
                            .blur(radius: 40)
                            .position(
                                x: index.isMultiple(of: 2) ? proxy.size.width * 0.1 : proxy.size.width * 0.95,
                                y: proxy.size.height * (0.12 + 0.4 * Double(index))
                            )
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 存入、刪除後的提示，可附「復原」。
@Observable
final class ToastCenter {
    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let mood: MascotMood?
        let actionTitle: String?
    }

    private(set) var current: Toast?
    private var action: (() -> Void)?
    private var dismissTask: Task<Void, Never>?

    func show(_ message: String, mood: MascotMood? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        dismissTask?.cancel()
        current = Toast(message: message, mood: mood, actionTitle: actionTitle)
        self.action = action
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            current = nil
        }
    }

    func performAction() {
        action?()
        dismiss()
    }

    func dismiss() {
        dismissTask?.cancel()
        current = nil
        action = nil
    }
}

struct ToastOverlay: View {
    @Environment(ToastCenter.self) var toast

    var body: some View {
        ZStack {
            toastContent
        }
        .animation(.snappy, value: toast.current)
    }

    @ViewBuilder
    private var toastContent: some View {
        if let current = toast.current {
            HStack(spacing: 12) {
                if let mood = current.mood {
                    MascotView(mood: mood, size: 40)
                }
                Text(current.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let title = current.actionTitle {
                    Button(title) { toast.performAction() }
                        .font(.subheadline.bold())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.horizontal, 16)
            .padding(.bottom, 72)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(current.id)
        }
    }
}

/// 空狀態引導：吉祥物招手。
struct EmptyHint: View {
    let symbol: String
    let title: String
    let message: String
    var mood: MascotMood = .empty

    var body: some View {
        VStack(spacing: 12) {
            MascotView(mood: mood, size: 120)
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
