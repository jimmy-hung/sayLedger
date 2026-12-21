import Foundation
import SayLedgerCore

/// 記一筆的流程狀態：聆聽 → 解析（同步、毫秒級）→ 確認卡 → 存入。
///
/// 所有等待都有上限：
/// - 一直沒聽到聲音 8 秒 → 自動切到打字
/// - 講完後靜音 N 秒（預設 2 秒）→ 自動停止並解析
/// - 單次聆聽最長 60 秒
@Observable
final class CaptureViewModel {
    enum Phase: Equatable {
        case typing
        case listening
        /// 句子有「共 X 元」：先選哪些品項合併成一筆
        case combo
        case review
    }

    /// 不確定時先問使用者，確認後才往下一步。
    enum Confirmation: Identifiable {
        case typos([TypoSuspect], text: String, source: TransactionSource)
        case totalTooSmall(total: Int, knownAmount: Int)

        var id: String {
            switch self {
            case .typos(let suspects, _, _): "typos-" + suspects.map(\.original).joined()
            case .totalTooSmall(let total, let known): "total-\(total)-\(known)"
            }
        }
    }

    var phase: Phase = .typing
    var transcript = ""
    var typedText = ""
    var notice: String?
    var listeningSeconds = 0
    var confirmation: Confirmation?
    /// 確認卡草稿。一句話提到多個地點時有多份（每個地點一份），否則只有一份。
    private(set) var drafts: [EditableDraft] = []
    /// 待選擇組合的草稿（有「共 X 元」的段落），依序一個一個選。
    private var comboQueue: [EditableDraft] = []
    /// 目前正在選擇組合的草稿。
    var comboDraft: EditableDraft? { comboQueue.first }

    private let store: LedgerStore
    private let voice = VoiceInputService()
    private var listenTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var lastHeardAt = Date.now

    init(store: LedgerStore) {
        self.store = store
    }

    // MARK: - 語音

    func startListening(silenceSeconds: Double) {
        stopTasks()
        transcript = ""
        notice = nil
        listeningSeconds = 0
        lastHeardAt = .now
        phase = .listening
        listenTask = Task { await runListening() }
        watchdogTask = Task { await runWatchdog(silenceSeconds: silenceSeconds) }
    }

    func stopListening() {
        voice.stop()
    }

    func switchToTyping() {
        stopTasks()
        voice.cancel()
        if !transcript.isEmpty { typedText = transcript }
        phase = .typing
    }

    private func runListening() async {
        guard await VoiceInputService.requestPermissions() else {
            fallBackToTyping("沒有麥克風或語音辨識權限。可以到「設定」開啟，或用鍵盤上的 🎙 聽寫。")
            return
        }
        guard phase == .listening else { return }
        do {
            let stream = try await voice.start()
            // 啟動麥克風期間使用者可能已經按了「改用打字」或關掉面板
            guard phase == .listening, !Task.isCancelled else {
                voice.cancel()
                return
            }
            for try await text in stream {
                transcript = text
                lastHeardAt = .now
            }
            finishListening()
        } catch is CancellationError {
            return
        } catch {
            if transcript.isEmpty {
                fallBackToTyping("沒聽到聲音，可以改用打字或鍵盤上的 🎙 聽寫。")
            } else {
                finishListening()
            }
        }
    }

    private func runWatchdog(silenceSeconds: Double) async {
        let startedAt = Date.now
        while phase == .listening, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            let now = Date.now
            listeningSeconds = Int(now.timeIntervalSince(startedAt))
            let silentFor = now.timeIntervalSince(lastHeardAt)
            let shouldStop = (transcript.isEmpty && silentFor > 8)
                || (!transcript.isEmpty && silentFor > silenceSeconds)
                || listeningSeconds >= 60
            if shouldStop {
                voice.stop()
                return
            }
        }
    }

    private func finishListening() {
        watchdogTask?.cancel()
        guard phase == .listening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            fallBackToTyping("沒聽到內容，可以改用打字。")
            return
        }
        parse(text, source: .voice)
    }

    private func fallBackToTyping(_ message: String) {
        stopTasks()
        voice.cancel()
        notice = message
        phase = .typing
    }

    // MARK: - 解析與存入

    func submitTyped() {
        let text = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        parse(text, source: .text)
    }

    /// 解析前先檢查疑似錯字；有的話跳出詢問，不自動改。
    private func parse(_ text: String, source: TransactionSource) {
        let suspects = TypoDetector.suspects(in: text)
        if !suspects.isEmpty {
            typedText = text
            phase = .typing
            confirmation = .typos(suspects, text: text, source: source)
            return
        }
        runParser(text, source: source)
    }

    /// 使用者回覆錯字詢問。
    func resolveTypos(_ suspects: [TypoSuspect], text: String, source: TransactionSource, accept: Bool) {
        confirmation = nil
        let finalText = accept ? TypoDetector.apply(suspects, to: text) : text
        typedText = finalText
        runParser(finalText, source: source)
    }

    private func runParser(_ text: String, source: TransactionSource) {
        let segments = RuleParser.parseSegments(text, context: store.parseContext())
        drafts = segments.map { store.makeDraft(from: $0, source: source) }
        let warnings = segments.flatMap(\.warnings)
        if warnings.contains(.truncatedText) {
            notice = "超過 \(RuleParser.maxLength) 字，後面的內容沒有解析。"
        } else if warnings.contains(.tooManyItems) {
            notice = "一個地點最多拆 \(RuleParser.maxItems) 筆，其餘請再記一次。"
        } else {
            notice = nil
        }
        for (parsed, draft) in zip(segments, drafts) where parsed.items.isEmpty {
            draft.items = [EditableItem(name: "", amountText: "", quantity: 1, categoryID: draft.items.first?.categoryID,
                                        isAllocated: false, suggestedCategoryID: nil)]
        }
        for case .totalTooSmall(let total, let known) in warnings {
            // 邏輯對不起來：先問，確認後才往下
            phase = .typing
            confirmation = .totalTooSmall(total: total, knownAmount: known)
            return
        }
        proceedAfterParse()
    }

    /// 解析完成（或使用者確認過疑問）後的下一步：有共用總額的段落依序選組合，否則直接到確認卡。
    func proceedAfterParse() {
        confirmation = nil
        guard !drafts.isEmpty else { return }
        comboQueue = drafts.filter(\.offersCombo)
        phase = comboQueue.isEmpty ? .review : .combo
    }

    // MARK: - 組合

    func applyCombo(selected: Set<UUID>, amount: Int) {
        comboDraft?.applyCombo(selected: selected, amount: amount)
        advanceCombo()
    }

    func skipCombo() {
        comboDraft?.resetItems()
        advanceCombo()
    }

    func editCombo(_ draft: EditableDraft) {
        guard draft.offersCombo else { return }
        comboQueue = [draft]
        phase = .combo
    }

    private func advanceCombo() {
        if !comboQueue.isEmpty { comboQueue.removeFirst() }
        phase = comboQueue.isEmpty ? .review : .combo
    }

    func backToInput() {
        if let draft = drafts.first, typedText.isEmpty { typedText = draft.rawText }
        drafts = []
        comboQueue = []
        confirmation = nil
        phase = .typing
    }

    func addEmptyItem(to draft: EditableDraft) {
        let categoryID = draft.items.last?.categoryID
        draft.items.append(EditableItem(name: "", amountText: "", quantity: 1, categoryID: categoryID,
                                        isAllocated: false, suggestedCategoryID: nil))
    }

    func reclassify(_ draft: EditableDraft) {
        store.reclassify(draft)
    }

    /// 全部段落都填好才能存。
    var canSaveAll: Bool { !drafts.isEmpty && drafts.allSatisfy(\.canSave) }

    /// 存入，回傳建立的交易（給 Toast 的「復原」用）。每個地點各自一組（不同 groupID）。
    func save() -> [LedgerTransaction] {
        guard canSaveAll else { return [] }
        return drafts.flatMap { store.save($0) }
    }

    func cancel() {
        stopTasks()
        voice.cancel()
    }

    private func stopTasks() {
        listenTask?.cancel()
        watchdogTask?.cancel()
        listenTask = nil
        watchdogTask = nil
    }
}
