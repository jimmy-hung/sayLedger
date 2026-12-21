import SayLedgerCore
import SwiftUI

/// 記一筆：打開就開始聆聽，停下來自動解析，確認卡確認後才存入。
struct CaptureView: View {
    @State var model: CaptureViewModel
    @Environment(ToastCenter.self) var toast
    @Environment(LedgerStore.self) var store
    @Environment(\.dismiss) var dismiss
    @AppStorage(SettingsKey.autoListen) var autoListen = true
    @AppStorage(SettingsKey.silenceSeconds) var silenceSeconds = 2.0
    @FocusState var isTextFocused: Bool
    @State var showManualForm = false

    init(store: LedgerStore) {
        _model = State(initialValue: CaptureViewModel(store: store))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .listening:
                    listeningView
                case .typing:
                    typingView
                case .combo:
                    if let draft = model.comboDraft {
                        ComboSelectionView(draft: draft, model: model)
                            // 多個段落依序選組合時，換段要重置勾選狀態
                            .id(draft.groupID)
                    }
                case .review:
                    if model.drafts.count > 1 {
                        SegmentedReviewView(drafts: model.drafts, model: model, onSave: save)
                    } else if let draft = model.drafts.first {
                        DraftReviewView(draft: draft, model: model, onSave: save)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                }
            }
            .themedScreen()
            .navigationDestination(isPresented: $showManualForm) {
                TransactionFormView(mode: .create) { dismiss() }
            }
        }
        .task {
            if autoListen {
                model.startListening(silenceSeconds: silenceSeconds)
            } else {
                isTextFocused = true
            }
        }
        .onDisappear { model.cancel() }
        .alert(confirmationTitle, isPresented: confirmationBinding, presenting: model.confirmation) { confirmation in
            confirmationActions(confirmation)
        } message: { confirmation in
            Text(confirmationMessage(confirmation))
        }
    }

    private var title: String {
        switch model.phase {
        case .combo: String(localized: "選擇組合", bundle: .l10n)
        case .review: String(localized: "確認內容", bundle: .l10n)
        case .typing, .listening: String(localized: "記一筆", bundle: .l10n)
        }
    }

    // MARK: - 不確定時的詢問

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { model.confirmation != nil }, set: { if !$0 { model.confirmation = nil } })
    }

    private var confirmationTitle: String {
        switch model.confirmation {
        case .typos: String(localized: "這裡是不是打錯字？", bundle: .l10n)
        case .totalTooSmall: String(localized: "總額對不起來", bundle: .l10n)
        case nil: ""
        }
    }

    private func confirmationMessage(_ confirmation: CaptureViewModel.Confirmation) -> String {
        switch confirmation {
        case .typos(let suspects, _, _):
            return suspects.map { "「\($0.original)」→「\($0.suggestion)」" }.joined(separator: "\n")
        case .totalTooSmall(let total, let known):
            return String(
                localized: "你說總共 \(Formatters.money(total))，但有標價的品項加起來已經是 \(Formatters.money(known))，缺金額的品項沒辦法分配。要繼續到下一步手動填寫，還是回去修改原句？",
                bundle: .l10n
            )
        }
    }

    @ViewBuilder
    private func confirmationActions(_ confirmation: CaptureViewModel.Confirmation) -> some View {
        switch confirmation {
        case .typos(let suspects, let text, let source):
            Button("改成建議的文字") {
                model.resolveTypos(suspects, text: text, source: source, accept: true)
            }
            Button("照原文繼續") {
                model.resolveTypos(suspects, text: text, source: source, accept: false)
            }
            Button("回去修改", role: .cancel) {
                model.confirmation = nil
                isTextFocused = true
            }
        case .totalTooSmall:
            Button("繼續") { model.proceedAfterParse() }
            Button("回去修改", role: .cancel) {
                model.backToInput()
                isTextFocused = true
            }
        }
    }

    // MARK: - 聆聽中

    private var listeningView: some View {
        VStack(spacing: 24) {
            Spacer()
            MascotView(mood: .listening, size: 160)
                .background(Circle().fill(Theme.mascotBackground).frame(width: 172, height: 172))

            Text(model.transcript.isEmpty ? String(localized: "請說…例如「午餐牛肉麵180用現金」", bundle: .l10n) : model.transcript)
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(model.transcript.isEmpty ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)

            Text("已聆聽 \(model.listeningSeconds) 秒・說完停頓一下會自動整理")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 16) {
                Button {
                    Telemetry.tap("switch_to_typing", screen: "capture_listening")
                    model.switchToTyping()
                    isTextFocused = true
                } label: {
                    Label("改用打字", systemImage: "keyboard")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)

                Button {
                    Telemetry.tap("stop_listening", screen: "capture_listening")
                    model.stopListening()
                } label: {
                    Label("說完了", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    // MARK: - 打字

    private var typingView: some View {
        Form {
            if let notice = model.notice {
                Section {
                    Label(notice, systemImage: "info.circle")
                        .foregroundStyle(Theme.warning)
                }
            }
            Section {
                TextField("例如：在全聯買牛奶85衛生紙199用LINE Pay付款", text: $model.typedText, axis: .vertical)
                    .lineLimit(2...6)
                    .focused($isTextFocused)
                    .submitLabel(.done)
                    .onSubmit { model.submitTyped() }
            } footer: {
                Text("也可以點鍵盤上的 🎙 直接用 iOS 聽寫。")
            }
            Section {
                Button {
                    Telemetry.tap("submit_text", screen: "capture_input")
                    model.submitTyped()
                } label: {
                    Label("整理成確認卡", systemImage: "text.badge.checkmark")
                }
                .disabled(model.typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    Telemetry.tap("voice_retry", screen: "capture_input")
                    isTextFocused = false
                    model.startListening(silenceSeconds: silenceSeconds)
                } label: {
                    Label("用語音說", systemImage: "mic")
                }

                Button {
                    Telemetry.tap("manual_form", screen: "capture_input")
                    model.switchToManualForm()
                    showManualForm = true
                } label: {
                    Label("手動填表單", systemImage: "square.and.pencil")
                }
            }
        }
    }

    // MARK: - 存入

    private func save() {
        let created = model.save()
        guard !created.isEmpty else { return }
        let total = created.reduce(0) { $0 + $1.amount }
        let message = created.count > 1
            ? String(localized: "已存入 \(created.count) 筆，共 \(Formatters.money(total))", bundle: .l10n)
            : String(localized: "已存入「\(created[0].displayName)」\(Formatters.money(total))", bundle: .l10n)
        toast.show(message, mood: .happy, actionTitle: String(localized: "復原", bundle: .l10n)) { [store] in
            store.softDelete(created)
        }
        dismiss()
    }
}
