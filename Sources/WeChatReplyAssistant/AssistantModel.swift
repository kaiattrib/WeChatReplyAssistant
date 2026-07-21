import SwiftUI
import AppKit

struct ReplySuggestion: Identifiable, Decodable, Hashable {
    let id = UUID()
    let tone: String
    let text: String

    enum CodingKeys: CodingKey { case tone, text }
}

struct ConversationHistoryEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let createdAt: Date
    let source: String
    let text: String
    let profileID: String?
}

struct ChatProfile: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var openingMessage: String
    var chatGoal: String
    var selfPersona: String
    var otherPersona: String
    var background: String
    var assistantRules: String
    var replyInstructions: String
}

@MainActor
final class AssistantModel: ObservableObject {
    @Published var suggestions: [ReplySuggestion] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isExpanded = false
    @Published var monitorStatus = "准备监听"
    @Published var countdownRemaining: Int?
    @Published private(set) var conversationHistory: [ConversationHistoryEntry] = []
    @Published private(set) var latestOCRText = ""
    @Published var currentOCRPreview = ""
    @Published var showingGoalAchieved = false
    @Published var goalAchievementMessage = ""
    @Published var showingAutoStop = false
    @Published var autoStopMessage = ""
    @Published var sendCountdownRemaining: Int?
    @Published var isStartingChat = false
    @Published var monitorSessionID = UUID()
    @Published private(set) var chatProfiles: [ChatProfile] = []

    @AppStorage("provider") var provider = "openai"
    @AppStorage("conversationContext") var context = ""
    @AppStorage("apiBaseURL") var apiBaseURL = "https://api.openai.com/v1"
    @AppStorage("apiKey") var apiKey = ""
    @AppStorage("modelName") var modelName = "gpt-4.1-mini"
    @AppStorage("systemPersona") var systemPersona = "你是一个懂人情世故、自然真诚的中文微信回复助手。你熟悉日常聊天、朋友沟通和职场交流，回复像真人，不使用生硬的客服腔。"
    @AppStorage("replyInstructions") var replyInstructions = "根据最近对话生成3条可以直接发送的回复，分别采用自然、热情、简短三种语气。保持用户原本的说话习惯，不编造事实，不替用户承诺未知事项，不自动添加称呼。"
    @AppStorage("chatGoal") var chatGoal = "自然延续对话，在尊重对方的前提下推进沟通。"
    @AppStorage("selfPersona") var selfPersona = "我是当前需要回复消息的人。回复应像我本人自然说出，不使用客服腔。"
    @AppStorage("otherPersona") var otherPersona = "根据聊天记录判断对方的语气和关系；信息不足时保持中性，不擅自猜测。"
    @AppStorage("conversationBackground") var conversationBackground = ""
    @AppStorage("openingMessage") var openingMessage = "结合之前的聊天内容，自然地开启新一轮对话，不要显得突兀。"
    @AppStorage("selectedChatProfileID") private var selectedChatProfileID = ""
    @AppStorage("automationMode") var automationMode = 0
    @AppStorage("autoReadEnabled") var autoReadEnabled = false
    @AppStorage("replyDelayMinimum") var replyDelayMinimum = 5
    @AppStorage("replyDelayMaximum") var replyDelayMaximum = 10
    @AppStorage("sendShortcut") var sendShortcut = "return"
    @AppStorage("sendShortcutMigrationV2") private var sendShortcutMigrationV2 = false
    @AppStorage("sendShortcutMigrationV3") private var sendShortcutMigrationV3 = false
    @AppStorage("sendShortcutMigrationV4") private var sendShortcutMigrationV4 = false
    @AppStorage("limitByTurns") var limitByTurns = true
    @AppStorage("maximumAutoChatTurns") var maximumAutoChatTurns = 20
    @AppStorage("limitByDuration") var limitByDuration = true
    @AppStorage("maximumAutoChatMinutes") var maximumAutoChatMinutes = 30
    @AppStorage("autoChatTurnCount") var autoChatTurnCount = 0
    @AppStorage("autoChatStartTimestamp") var autoChatStartTimestamp = 0.0
    @AppStorage("sendDelayMinimum") var sendDelayMinimum = 2
    @AppStorage("sendDelayMaximum") var sendDelayMaximum = 5
    @AppStorage("pauseWhenUnanswered") var pauseWhenUnanswered = true
    @AppStorage("maximumUnansweredMessages") var maximumUnansweredMessages = 3
    @AppStorage("consecutiveUnansweredMessages") var consecutiveUnansweredMessages = 0

    init() {
        if let data = UserDefaults.standard.data(forKey: "conversationHistory"),
           let entries = try? JSONDecoder().decode([ConversationHistoryEntry].self, from: data) {
            conversationHistory = entries
            latestOCRText = entries.last(where: { $0.source == "OCR 自动识别" })?.text ?? ""
        }
        if !sendShortcutMigrationV2 {
            sendShortcut = "commandReturn"
            sendShortcutMigrationV2 = true
        }
        if !sendShortcutMigrationV3 {
            sendShortcut = "smart"
            sendShortcutMigrationV3 = true
        }
        if !sendShortcutMigrationV4 {
            sendShortcut = "return"
            sendShortcutMigrationV4 = true
        }
        loadChatProfiles()
    }

    var currentChatProfileName: String {
        chatProfiles.first(where: { $0.id.uuidString == selectedChatProfileID })?.name ?? "默认对象"
    }

    var isPurposefulChatActive: Bool {
        autoReadEnabled || isStartingChat
    }

    func createChatProfile(named rawName: String) {
        saveCurrentChatProfile()
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let profile = makeProfile(id: UUID(), name: name)
        chatProfiles.append(profile)
        selectedChatProfileID = profile.id.uuidString
        persistChatProfiles()
        objectWillChange.send()
    }

    func selectChatProfile(_ id: UUID) {
        guard id.uuidString != selectedChatProfileID else { return }
        saveCurrentChatProfile()
        guard let profile = chatProfiles.first(where: { $0.id == id }) else { return }
        selectedChatProfileID = id.uuidString
        apply(profile)
        persistChatProfiles()
        suggestions = []
        currentOCRPreview = ""
    }

    func renameCurrentChatProfile(_ rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = currentChatProfileIndex else { return }
        chatProfiles[index].name = name
        persistChatProfiles()
    }

    func deleteCurrentChatProfile() {
        guard chatProfiles.count > 1, let index = currentChatProfileIndex else { return }
        chatProfiles.remove(at: index)
        let replacement = chatProfiles[0]
        selectedChatProfileID = replacement.id.uuidString
        apply(replacement)
        persistChatProfiles()
    }

    func saveCurrentChatProfile() {
        guard let index = currentChatProfileIndex else { return }
        let name = chatProfiles[index].name
        chatProfiles[index] = makeProfile(id: chatProfiles[index].id, name: name)
        persistChatProfiles()
    }

    private var currentChatProfileIndex: Int? {
        chatProfiles.firstIndex(where: { $0.id.uuidString == selectedChatProfileID })
    }

    private func loadChatProfiles() {
        if let data = UserDefaults.standard.data(forKey: "chatProfiles"),
           let profiles = try? JSONDecoder().decode([ChatProfile].self, from: data), !profiles.isEmpty {
            chatProfiles = profiles
            if let selected = profiles.first(where: { $0.id.uuidString == selectedChatProfileID }) {
                apply(selected)
            } else if let first = profiles.first {
                selectedChatProfileID = first.id.uuidString
                apply(first)
            }
        } else {
            let profile = makeProfile(id: UUID(), name: "默认对象")
            chatProfiles = [profile]
            selectedChatProfileID = profile.id.uuidString
            persistChatProfiles()
        }
    }

    private func makeProfile(id: UUID, name: String) -> ChatProfile {
        ChatProfile(
            id: id, name: name, openingMessage: openingMessage, chatGoal: chatGoal,
            selfPersona: selfPersona, otherPersona: otherPersona,
            background: conversationBackground, assistantRules: systemPersona,
            replyInstructions: replyInstructions
        )
    }

    private func apply(_ profile: ChatProfile) {
        openingMessage = profile.openingMessage
        chatGoal = profile.chatGoal
        selfPersona = profile.selfPersona
        otherPersona = profile.otherPersona
        conversationBackground = profile.background
        systemPersona = profile.assistantRules
        replyInstructions = profile.replyInstructions
    }

    private func persistChatProfiles() {
        if let data = try? JSONEncoder().encode(chatProfiles) {
            UserDefaults.standard.set(data, forKey: "chatProfiles")
        }
    }

    func selectProvider(_ value: String) {
        provider = value
        switch value {
        case "volcengine":
            apiBaseURL = "https://ark.cn-beijing.volces.com/api/v3"
            modelName = "ep-20260720235345-4dd8h"
        case "openai":
            apiBaseURL = "https://api.openai.com/v1"
            modelName = "gpt-4.1-mini"
        default:
            break
        }
    }

    func loadContextFromClipboard() async {
        context = NSPasteboard.general.string(forType: .string) ?? ""
        isExpanded = true
        recordConversation(context, source: "剪贴板导入")
        await generate()
    }

    func clearConversation() {
        context = ""
        suggestions = []
        errorMessage = nil
        showingGoalAchieved = false
        goalAchievementMessage = ""
        conversationHistory = []
        latestOCRText = ""
        UserDefaults.standard.removeObject(forKey: "conversationHistory")
        isExpanded = true
    }

    func recordConversation(_ text: String, source: String) {
        let cleanText = normalizedConversationText(text, source: source)
        guard !cleanText.isEmpty else { return }
        if conversationHistory.last?.text == cleanText && conversationHistory.last?.source == source { return }
        conversationHistory.append(.init(id: UUID(), createdAt: Date(), source: source, text: cleanText, profileID: selectedChatProfileID))
        if conversationHistory.count > 100 { conversationHistory.removeFirst(conversationHistory.count - 100) }
        if source == "OCR 自动识别" { latestOCRText = cleanText }
        if let data = try? JSONEncoder().encode(conversationHistory) {
            UserDefaults.standard.set(data, forKey: "conversationHistory")
        }
    }

    private func normalizedConversationText(_ text: String, source: String) -> String {
        let lines = text
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "" }
        guard source == "OCR 自动识别" || source == "主动开场" else {
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return lines.map { line in
            if line.hasPrefix("我：") || line.hasPrefix("对方：") || line.hasPrefix("记录：") { return line }
            if line.hasPrefix("我:") { return "我：\(line.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines))" }
            if line.hasPrefix("对方:") { return "对方：\(line.dropFirst(3).trimmingCharacters(in: .whitespacesAndNewlines))" }
            return "记录：\(line)"
        }
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func toggleMessageMonitoring() {
        autoReadEnabled.toggle()
        if autoReadEnabled {
            monitorSessionID = UUID()
            autoChatTurnCount = 0
            consecutiveUnansweredMessages = 0
            autoChatStartTimestamp = Date().timeIntervalSince1970
            monitorStatus = "正在监听新消息"
        } else {
            countdownRemaining = nil
            sendCountdownRemaining = nil
            monitorStatus = "监听已关闭"
        }
    }

    func startPurposefulChat() async {
        guard !apiKey.isEmpty else {
            errorMessage = "请先在设置中填写 API Key"
            SettingsWindowController.shared.show(model: self)
            return
        }
        autoReadEnabled = true
        monitorSessionID = UUID()
        isStartingChat = true
        autoChatTurnCount = 0
        consecutiveUnansweredMessages = 0
        autoChatStartTimestamp = Date().timeIntervalSince1970
        suggestions = []
        errorMessage = nil
        isLoading = true
        monitorStatus = "AI 正在生成开场问候"

        let history = conversationHistory
            .filter { $0.profileID == nil || $0.profileID == selectedChatProfileID }
            .suffix(12)
            .map { $0.text }
            .joined(separator: "\n")
        let openingContext = """
        现在要主动开启一轮新的微信聊天，而不是回复一条刚收到的消息。
        之前的对话记录：
        \(history.isEmpty ? "暂无历史记录" : history)

        开场补充要求：
        \(openingMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自然开启对话" : openingMessage)

        请结合聊天目的、双方人设、背景信息和历史对话，生成适合主动发送的第一句问候。
        """

        do {
            let result = try await LLMClient(baseURL: apiBaseURL, apiKey: apiKey, model: modelName)
                .suggestReplies(
                    conversation: openingContext,
                    persona: systemPersona,
                    instructions: replyInstructions,
                    chatGoal: chatGoal,
                    selfPersona: selfPersona,
                    otherPersona: otherPersona,
                    background: conversationBackground
                )
            if result.goalAchieved {
                autoReadEnabled = false
                isStartingChat = false
                isLoading = false
                goalAchievementMessage = result.goalReason
                showingGoalAchieved = true
                monitorStatus = "目标已达成"
                return
            }
            suggestions = result.suggestions
        } catch {
            errorMessage = error.localizedDescription
            autoReadEnabled = false
            isStartingChat = false
            isLoading = false
            return
        }

        guard let message = suggestions.first?.text else {
            errorMessage = "AI 没有生成可用的开场问候"
            autoReadEnabled = false
            isStartingChat = false
            isLoading = false
            return
        }
        isLoading = false
        monitorStatus = "等待发送 AI 开场问候"
        let shouldSend = await waitBeforeAutomaticSend(cancelWhenMonitoringStops: true)
        guard shouldSend else {
            isStartingChat = false
            return
        }
        if AccessibilityService.insertIntoWeChat(message, sendAfterInsert: true, sendShortcut: sendShortcut) {
            recordConversation("我：\(message)", source: "主动开场")
            registerOutgoingMessage()
            try? await Task.sleep(for: .seconds(2))
            isStartingChat = false
            monitorStatus = "正在监听新消息"
        } else {
            errorMessage = "无法定位微信输入框，请确认微信窗口已打开并授予辅助功能权限"
            autoReadEnabled = false
            isStartingChat = false
        }
    }

    func stopPurposefulChat() {
        autoReadEnabled = false
        isStartingChat = false
        countdownRemaining = nil
        sendCountdownRemaining = nil
        monitorSessionID = UUID()
        monitorStatus = "聊天已停止"
        isLoading = false
    }

    func canStartAutomaticTurn() -> Bool {
        if autoChatStartTimestamp == 0 {
            autoChatStartTimestamp = Date().timeIntervalSince1970
            autoChatTurnCount = 0
        }
        if limitByDuration {
            let elapsed = Date().timeIntervalSince1970 - autoChatStartTimestamp
            if elapsed >= Double(maximumAutoChatMinutes * 60) {
                stopAutomaticChat(reason: "已达到自动聊天时间上限：\(maximumAutoChatMinutes) 分钟")
                return false
            }
        }
        if limitByTurns && autoChatTurnCount >= maximumAutoChatTurns {
            stopAutomaticChat(reason: "已达到自动聊天轮次上限：\(maximumAutoChatTurns) 轮")
            return false
        }
        autoChatTurnCount += 1
        return true
    }

    func registerIncomingReply() {
        consecutiveUnansweredMessages = 0
    }

    func registerOutgoingMessage() {
        consecutiveUnansweredMessages += 1
        if pauseWhenUnanswered && consecutiveUnansweredMessages >= maximumUnansweredMessages {
            stopAutomaticChat(reason: "已连续发送 \(consecutiveUnansweredMessages) 条消息，对方尚未回复")
        }
    }

    func finishAutomaticTurn() {
        guard autoReadEnabled else { return }
        if limitByTurns && autoChatTurnCount >= maximumAutoChatTurns {
            stopAutomaticChat(reason: "已完成设定的 \(maximumAutoChatTurns) 轮自动聊天")
        }
    }

    func enforceAutomaticTimeLimit() {
        guard autoReadEnabled, limitByDuration, autoChatStartTimestamp > 0 else { return }
        let elapsed = Date().timeIntervalSince1970 - autoChatStartTimestamp
        if elapsed >= Double(maximumAutoChatMinutes * 60) {
            stopAutomaticChat(reason: "已达到自动聊天时间上限：\(maximumAutoChatMinutes) 分钟")
        }
    }

    private func stopAutomaticChat(reason: String) {
        autoReadEnabled = false
        countdownRemaining = nil
        sendCountdownRemaining = nil
        monitorStatus = "自动聊天已停止"
        autoStopMessage = reason
        showingAutoStop = true
    }

    func generate(isAutomatic: Bool = false) async {
        let input = context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            errorMessage = "请先粘贴最近的聊天内容"
            isExpanded = true
            return
        }
        guard !apiKey.isEmpty else {
            errorMessage = "请先在设置中填写 API Key"
            SettingsWindowController.shared.show(model: self)
            return
        }

        isLoading = true
        errorMessage = nil
        do {
            let result = try await LLMClient(baseURL: apiBaseURL, apiKey: apiKey, model: modelName)
                .suggestReplies(
                    conversation: input,
                    persona: systemPersona,
                    instructions: replyInstructions,
                    chatGoal: chatGoal,
                    selfPersona: selfPersona,
                    otherPersona: otherPersona,
                    background: conversationBackground
                )
            if result.goalAchieved {
                suggestions = []
                autoReadEnabled = false
                countdownRemaining = nil
                monitorStatus = "目标已达成"
                goalAchievementMessage = result.goalReason
                showingGoalAchieved = true
                isExpanded = false
                isLoading = false
                return
            }
            suggestions = result.suggestions
            isExpanded = false
            if let first = suggestions.first {
                if automationMode == 1 {
                    _ = AccessibilityService.insertIntoWeChat(first.text, sendAfterInsert: false, sendShortcut: "return")
                } else if automationMode == 2 {
                    let shouldSend = await waitBeforeAutomaticSend(cancelWhenMonitoringStops: isAutomatic)
                    if shouldSend {
                        if AccessibilityService.insertIntoWeChat(first.text, sendAfterInsert: true, sendShortcut: sendShortcut) {
                            registerOutgoingMessage()
                        }
                    }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            isExpanded = true
        }
        isLoading = false
    }

    private func waitBeforeAutomaticSend(cancelWhenMonitoringStops: Bool) async -> Bool {
        let minimum = max(0, min(sendDelayMinimum, 120))
        let maximum = max(minimum, min(sendDelayMaximum, 120))
        let delay = Int.random(in: minimum...maximum)
        guard delay > 0 else { return true }
        monitorStatus = "等待发送"
        for remaining in stride(from: delay, through: 1, by: -1) {
            if cancelWhenMonitoringStops && !autoReadEnabled {
                sendCountdownRemaining = nil
                return false
            }
            sendCountdownRemaining = remaining
            try? await Task.sleep(for: .seconds(1))
        }
        sendCountdownRemaining = nil
        return !cancelWhenMonitoringStops || autoReadEnabled
    }

    func choose(_ suggestion: ReplySuggestion) {
        if !AccessibilityService.insertIntoWeChat(suggestion.text, sendAfterInsert: false, sendShortcut: "return") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(suggestion.text, forType: .string)
            errorMessage = "已复制。请回到微信按 ⌘V"
        } else {
            errorMessage = nil
        }
    }
}
