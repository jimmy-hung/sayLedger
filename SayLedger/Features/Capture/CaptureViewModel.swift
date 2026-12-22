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
    private var didSave = false
    /// 語音聆聽從開始到結束的時間（Performance）。
    private var voiceTrace: PerfTrace?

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
        Telemetry.log(.captureStarted(source: "voice"))
        voiceTrace?.stop()
        voiceTrace = Telemetry.startTrace("voice_session")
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
            fallBackToTyping(String(localized: "沒有麥克風或語音辨識權限。可以到「設定」開啟，或用鍵盤上的 🎙 聽寫。", bundle: .l10n), reason: "no_permission")
            return
        }
        guard phase == .listening else { return }
        do {
            let stream = try await voice.start(localeIdentifier: L10n.parsingLanguage.speechLocaleIdentifier)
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
            Telemetry.record(error, context: "voice_recognition")
            if transcript.isEmpty {
                fallBackToTyping(String(localized: "沒聽到聲音，可以改用打字或鍵盤上的 🎙 聽寫。", bundle: .l10n), reason: "recognition_error")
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
            fallBackToTyping(String(localized: "沒聽到內容，可以改用打字。", bundle: .l10n), reason: "empty_transcript")
            return
        }
        voiceTrace?.set("result", "transcribed")
        voiceTrace?.stop()
        parse(text, source: .voice)
    }

    private func fallBackToTyping(_ message: String, reason: String) {
        Telemetry.log(.voiceFallback(reason: reason))
        voiceTrace?.set("result", reason)
        voiceTrace?.stop()
        stopTasks()
        voice.cancel()
        notice = message
        phase = .typing
    }

    // MARK: - 解析與存入

    func submitTyped() {
        let text = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Telemetry.log(.captureStarted(source: "text"))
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
        Telemetry.log(.typoPrompt(accepted: accept))
        let finalText = accept ? TypoDetector.apply(suspects, to: text) : text
        typedText = finalText
        runParser(finalText, source: source)
    }

    private func runParser(_ text: String, source: TransactionSource) {
        // 解析＋建立確認卡的耗時：規則引擎應該是毫秒級，變慢代表詞彙或帳本資料量出問題
        let segments = Telemetry.measure("capture_parse") { trace in
            let segments = RuleParser.parseSegments(text, context: store.parseContext(), language: L10n.parsingLanguage.parserLanguage)
            drafts = segments.map { store.makeDraft(from: $0, source: source) }
            trace.set("segments", segments.count)
            trace.set("items", segments.map(\.items.count).reduce(0, +))
            trace.set("source", source.rawValue)
            return segments
        }
        let warnings = segments.flatMap(\.warnings)
        Telemetry.log(.captureParsed(
            segments: segments.count,
            items: segments.map(\.items.count).reduce(0, +),
            hasPayment: segments.contains { $0.paymentName != nil },
            hasSharedTotal: segments.contains { $0.sharedTotal != nil },
            warnings: warnings.map(Self.warningCode)
        ))
        if warnings.contains(.truncatedText) {
            notice = String(localized: "超過 \(RuleParser.maxLength) 字，後面的內容沒有解析。", bundle: .l10n)
        } else if warnings.contains(.tooManyItems) {
            notice = String(localized: "一個地點最多拆 \(RuleParser.maxItems) 筆，其餘請再記一次。", bundle: .l10n)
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
        if phase == .combo { Telemetry.log(.comboShown) }
    }

    // MARK: - 組合

    func applyCombo(selected: Set<UUID>, amount: Int) {
        comboDraft?.applyCombo(selected: selected, amount: amount)
        Telemetry.log(.comboApplied(pickedItems: selected.count))
        advanceCombo()
    }

    func skipCombo() {
        comboDraft?.resetItems()
        Telemetry.log(.comboSkipped)
        advanceCombo()
    }

    func editCombo(_ draft: EditableDraft) {
        guard draft.offersCombo else { return }
        comboQueue = [draft]
        phase = .combo
        Telemetry.log(.comboShown)
    }

    private func advanceCombo() {
        if !comboQueue.isEmpty { comboQueue.removeFirst() }
        phase = comboQueue.isEmpty ? .review : .combo
        if phase == .combo { Telemetry.log(.comboShown) }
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
        var created: [LedgerTransaction] = []
        Telemetry.measure("capture_save") { trace in
            for draft in drafts {
                let saved = store.save(draft)
                created += saved
                logSaved(draft, transactions: saved)
            }
            trace.set("items", created.count)
        }
        if !created.isEmpty {
            didSave = true
            Telemetry.log(.captureSaved(
                segments: drafts.count,
                items: created.count,
                source: drafts.first?.source.rawValue ?? ""
            ))
        }
        return created
    }

    /// 每個地點一筆 `transaction_saved`；使用者有手動修正時另記 `draft_corrected`。
    private func logSaved(_ draft: EditableDraft, transactions: [LedgerTransaction]) {
        guard let first = transactions.first else { return }
        Telemetry.log(.transactionSaved(
            kind: draft.kind.rawValue,
            items: transactions.count,
            category: Self.categoryCode(first.category),
            usedDefaultPayment: draft.isUsingDefaultPayment,
            source: draft.source.rawValue
        ))
        if draft.categoryChanges > 0 || draft.paymentChanged || draft.merchantChanged {
            Telemetry.log(.draftCorrected(
                categoryChanges: draft.categoryChanges,
                paymentChanged: draft.paymentChanged,
                merchantChanged: draft.merchantChanged
            ))
        }
    }

    /// 分析用的分類代號：預設分類回傳代號，使用者自訂的名稱不送出。
    private static func categoryCode(_ category: LedgerCategory?) -> String {
        guard let category else { return "none" }
        let defaults = category.type == .income ? DefaultNames.incomeCategories : DefaultNames.expenseCategories
        return defaults.first { DefaultNames.existing($0, in: [category.name]) != nil } ?? "custom"
    }

    private static func warningCode(_ warning: ParseWarning) -> String {
        switch warning {
        case .truncatedText: "truncated"
        case .tooManyItems: "too_many_items"
        case .nothingFound: "nothing_found"
        case .totalTooSmall: "total_too_small"
        }
    }

    /// 改用手動表單：停止聆聽，之後關閉面板不算「取消」（表單有自己的存檔流程）。
    func switchToManualForm() {
        didSave = true
        stopTasks()
        voice.cancel()
    }

    /// 面板關閉時呼叫（存入後也會呼叫）。沒存就關掉才記錄「取消」，並記下停在哪個階段。
    func cancel() {
        if !didSave { Telemetry.log(.captureCancelled(phase: "\(phase)")) }
        voiceTrace?.stop()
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
