import AppKit
import Vision
import CoreGraphics

@MainActor
final class ChatMonitor {
    private weak var model: AssistantModel?
    private var timer: Timer?
    private var isChecking = false
    private var stableText = ""
    private var requestedPermission = false
    private var pendingGeneration: Task<Void, Never>?
    private var pendingGenerationID = UUID()
    private var observedSessionID = UUID()

    init(model: AssistantModel) {
        self.model = model
    }

    func start() {
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkForNewMessages() }
        }
        Task { await checkForNewMessages() }
    }

    private func checkForNewMessages() async {
        guard let model else { return }
        if observedSessionID != model.monitorSessionID {
            observedSessionID = model.monitorSessionID
            stableText = ""
            pendingGeneration?.cancel()
            model.countdownRemaining = nil
        }
        model.enforceAutomaticTimeLimit()
        guard model.autoReadEnabled, !model.isStartingChat, !model.isLoading, !isChecking else { return }
        guard CGPreflightScreenCaptureAccess() else {
            model.monitorStatus = "需要屏幕录制权限"
            if !requestedPermission {
                requestedPermission = true
                _ = CGRequestScreenCaptureAccess()
            }
            return
        }

        isChecking = true
        defer { isChecking = false }
        do {
            guard let text = try await WeChatOCRService.readCurrentConversation(), !text.isEmpty else {
                model.monitorStatus = "等待微信聊天窗口"
                return
            }
            model.currentOCRPreview = text
            model.monitorStatus = "正在监听新消息"

            if stableText.isEmpty {
                stableText = text
                return
            }
            guard text != stableText else { return }

            // Every visible message change restarts the quiet-period countdown.
            stableText = text
            let latestLine = text.split(separator: "\n").last.map(String.init) ?? ""
            guard latestLine.hasPrefix("对方：") else {
                model.monitorStatus = "等待对方回复"
                return
            }
            model.registerIncomingReply()
            model.suggestions = []
            scheduleGeneration(for: text, model: model)
        } catch {
            model.monitorStatus = "识别失败：\(error.localizedDescription)"
        }
    }

    private func scheduleGeneration(for text: String, model: AssistantModel) {
        pendingGeneration?.cancel()
        let generationID = UUID()
        pendingGenerationID = generationID
        let minimum = max(1, min(model.replyDelayMinimum, 120))
        let maximum = max(minimum, min(model.replyDelayMaximum, 120))
        let delay = Int.random(in: minimum...maximum)
        model.monitorStatus = "等待对方发完"
        model.countdownRemaining = delay
        pendingGeneration = Task { @MainActor [weak model] in
            guard let model else { return }
            for remaining in stride(from: delay, through: 1, by: -1) {
                guard !Task.isCancelled, self.pendingGenerationID == generationID, model.autoReadEnabled else {
                    if self.pendingGenerationID == generationID { model.countdownRemaining = nil }
                    return
                }
                model.countdownRemaining = remaining
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, self.pendingGenerationID == generationID, model.autoReadEnabled else { return }
            guard model.canStartAutomaticTurn() else { return }
            model.countdownRemaining = nil
            model.context = text
            model.recordConversation(text, source: "OCR 自动识别")
            model.monitorStatus = "正在生成回复"
            await model.generate(isAutomatic: true)
            model.finishAutomaticTurn()
            guard !Task.isCancelled, self.pendingGenerationID == generationID else { return }
            model.monitorStatus = "正在监听新消息"
        }
    }
}

enum WeChatOCRService {
    private struct OCRLine {
        let minX: CGFloat
        let maxX: CGFloat
        let midX: CGFloat
        let midY: CGFloat
        let text: String
    }

    static func readCurrentConversation() async throws -> String? {
        guard let windowID = weChatWindowID(),
              let image = CGWindowListCreateImage(.null, .optionIncludingWindow, windowID, [.boundsIgnoreFraming, .bestResolution]) else {
            return nil
        }

        // Keep only the message timeline. The composer starts around the lower third
        // of the WeChat window, and any draft text there must not become chat history.
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let cropRect = CGRect(x: width * 0.25, y: height * 0.13, width: width * 0.75, height: height * 0.55).integral
        guard let chatImage = image.cropping(to: cropRect) else { return nil }

        return try await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: chatImage, options: [:])
            try handler.perform([request])
            let lines = (request.results ?? [])
                .compactMap { observation -> OCRLine? in
                    guard let candidate = observation.topCandidates(1).first,
                          candidate.confidence >= 0.55,
                          let text = cleanRecognizedText(candidate.string) else { return nil }
                    return OCRLine(
                        minX: observation.boundingBox.minX,
                        maxX: observation.boundingBox.maxX,
                        midX: observation.boundingBox.midX,
                        midY: observation.boundingBox.midY,
                        text: text
                    )
                }
                .sorted { lhs, rhs in
                    abs(lhs.midY - rhs.midY) > 0.025 ? lhs.midY > rhs.midY : lhs.minX < rhs.minX
                }
                .map { line in
                    return "\(speaker(for: line))：\(line.text)"
                }
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    private static func speaker(for line: OCRLine) -> String {
        // WeChat's incoming bubbles are left aligned and outgoing bubbles are right aligned.
        // Text boxes can be wide, so use both edges before falling back to the center point.
        if line.minX < 0.30, line.midX < 0.62 { return "对方" }
        if line.maxX > 0.70, line.minX > 0.25 { return "我" }
        if line.midX <= 0.50 { return "对方" }
        if line.midX >= 0.58 { return "我" }
        return "记录"
    }

    private static func cleanRecognizedText(_ rawText: String) -> String? {
        let text = rawText
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // Ignore avatar edges, bubble tails and toolbar icons recognized as strings such as "∞~".
        let meaningful = text.range(
            of: #"[A-Za-z0-9\u4E00-\u9FFF]"#,
            options: .regularExpression
        ) != nil
        guard meaningful else { return nil }

        // Extremely repetitive OCR fragments are usually UI decoration, not a chat message.
        let compact = text.filter { !$0.isWhitespace }
        if compact.count >= 4, Set(compact).count == 1 { return nil }
        return text
    }

    private static func weChatWindowID() -> CGWindowID? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for window in windows {
            let owner = (window[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            let layer = window[kCGWindowLayer as String] as? Int ?? -1
            guard (owner == "wechat" || owner == "微信"), layer == 0 else { continue }
            if let number = window[kCGWindowNumber as String] as? NSNumber {
                return CGWindowID(number.uint32Value)
            }
        }
        return nil
    }
}
