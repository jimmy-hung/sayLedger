import AVFoundation
import Foundation
import Speech

nonisolated enum VoiceInputError: LocalizedError {
    case recognizerUnavailable
    case audioEngineFailed

    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable: String(localized: "目前無法使用語音辨識，請改用打字。", bundle: .l10n)
        case .audioEngineFailed: String(localized: "麥克風啟動失敗，請改用打字。", bundle: .l10n)
        }
    }
}

/// 讓不是 Sendable 的物件可以被音訊執行緒的 closure 捕捉。
/// 只用在「建立後不再變動、且本身是執行緒安全」的物件（例如 recognition request 的 append）。
nonisolated struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

/// 包裝 SFSpeechRecognizer。
///
/// 穩定性設計（對應 Muse 版「第二次語音沒反應」的問題）：
/// - 每次 `start()` 先完整拆掉上一次的 engine／request／task，再建立全新實例
/// - 同一時間只會有一個辨識工作
/// - `stop()` 送出 endAudio 後最多等 1.5 秒拿最終結果，逾時就直接結束串流，不會卡住
/// - 權限只在第一次詢問，之後 iOS 會記住
///
/// 這個類別刻意標成 nonisolated：音訊 tap 與辨識 callback 都跑在背景執行緒，
/// 如果被推斷成 MainActor，Swift 6 會在執行期觸發隔離檢查而 crash。
nonisolated final class VoiceInputService: @unchecked Sendable {
    private let lock = NSLock()
    /// 音訊 session 的啟用／停用都排在這條序列佇列上：
    /// 不佔用主執行緒（避免 UI 卡頓），也保證「先停舊的、再開新的」順序不會亂。
    private let sessionQueue = DispatchQueue(label: "tw.sayledger.audio-session", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var continuation: AsyncThrowingStream<String, Error>.Continuation?
    private var sessionID: UUID?

    static func requestPermissions() async -> Bool {
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    /// 開始聆聽，回傳逐步更新的辨識文字。
    /// `@concurrent`：一定在背景執行，`setActive` 可能等上數百毫秒，不能卡住主執行緒。
    @concurrent
    func start(localeIdentifier: String = "zh-TW") async throws -> AsyncThrowingStream<String, Error> {
        cancel()

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
            throw VoiceInputError.recognizerUnavailable
        }

        try sessionQueue.sync {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            // 裝置上辨識：不上傳語音、沒有 1 分鐘限制
            request.requiresOnDeviceRecognition = true
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let box = UncheckedSendableBox(request)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.value.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw VoiceInputError.audioEngineFailed
        }

        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                continuation.yield(result.bestTranscription.formattedString)
                if result.isFinal { continuation.finish() }
            } else if let error {
                continuation.finish(throwing: error)
            }
        }

        let sessionID = UUID()
        lock.withLock {
            self.engine = engine
            self.request = request
            self.task = task
            self.continuation = continuation
            self.sessionID = sessionID
        }
        // 只拆掉「自己這一次」的 session，避免舊串流結束時誤關新的聆聽
        continuation.onTermination = { [weak self] _ in
            self?.cancel(onlyIf: sessionID)
        }
        return stream
    }

    /// 使用者按停止或靜音逾時：送出 endAudio，等最終結果（最多 1.5 秒）。
    func stop() {
        let session = lock.withLock { Session(engine: engine, request: request, task: task, continuation: continuation) }
        session.engine?.stop()
        session.engine?.inputNode.removeTap(onBus: 0)
        session.request?.endAudio()
        let box = UncheckedSendableBox(session.continuation)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
            box.value?.finish()
        }
    }

    /// 完整拆除，可重複呼叫。
    func cancel() {
        cancel(onlyIf: nil)
    }

    private func cancel(onlyIf expectedSession: UUID?) {
        let session: Session? = lock.withLock {
            if let expectedSession, expectedSession != self.sessionID { return nil }
            let current = Session(engine: engine, request: request, task: task, continuation: continuation)
            engine = nil
            request = nil
            task = nil
            continuation = nil
            sessionID = nil
            return current
        }
        guard let session else { return }
        session.task?.cancel()
        session.request?.endAudio()
        if let engine = session.engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        session.continuation?.finish()
        sessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private nonisolated struct Session {
        let engine: AVAudioEngine?
        let request: SFSpeechAudioBufferRecognitionRequest?
        let task: SFSpeechRecognitionTask?
        let continuation: AsyncThrowingStream<String, Error>.Continuation?
    }
}
