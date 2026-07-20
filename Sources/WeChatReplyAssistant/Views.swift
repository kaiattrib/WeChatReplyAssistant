import SwiftUI

struct SuggestionPanel: View {
    @ObservedObject var model: AssistantModel
    @State private var showingClearConfirmation = false
    @State private var showingAutoSendConfirmation = false
    @State private var showingStartChatConfirmation = false
    @State private var showingNewProfile = false
    @State private var newProfileName = ""

    private var automationModeTitle: String {
        switch model.automationMode {
        case 1: return "自动填入"
        case 2: return "自动发送"
        default: return "只给建议"
        }
    }

    private var ocrPreviewLines: [(speaker: String, text: String)] {
        let lines = model.currentOCRPreview.split(separator: "\n").map { rawLine -> (String, String) in
            let line = String(rawLine)
            for speaker in ["我", "对方", "记录"] {
                let prefix = "\(speaker)："
                if line.hasPrefix(prefix) { return (speaker, String(line.dropFirst(prefix.count))) }
            }
            return ("识别", line)
        }
        return Array(lines.suffix(3))
    }

    private var shouldShowOCRPreview: Bool {
        !model.currentOCRPreview.isEmpty && model.suggestions.isEmpty && (model.countdownRemaining != nil || model.isLoading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("AI 回复建议", systemImage: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                if model.autoReadEnabled {
                    Text(model.monitorStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let remaining = model.countdownRemaining {
                        Label("\(remaining) 秒", systemImage: "timer")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.13), in: Capsule())
                    }
                    if let remaining = model.sendCountdownRemaining {
                        Label("发送 \(remaining) 秒", systemImage: "paperplane.fill")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.green.opacity(0.13), in: Capsule())
                    }
                }
                Spacer()
                if model.isLoading { ProgressView().controlSize(.small) }
                Menu {
                    ForEach(model.chatProfiles) { profile in
                        Button {
                            model.selectChatProfile(profile.id)
                        } label: {
                            Label(profile.name, systemImage: profile.name == model.currentChatProfileName ? "checkmark" : "person")
                        }
                    }
                    Divider()
                    Button("新建聊天对象…", systemImage: "person.badge.plus") {
                        newProfileName = ""
                        showingNewProfile = true
                    }
                } label: {
                    Label(model.currentChatProfileName, systemImage: "person.crop.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button {
                    if model.isPurposefulChatActive {
                        model.stopPurposefulChat()
                    } else {
                        showingStartChatConfirmation = true
                    }
                } label: {
                    Label(
                        model.isPurposefulChatActive ? "聊天中" : "开始聊天",
                        systemImage: model.isPurposefulChatActive ? "stop.circle.fill" : "play.fill"
                    )
                        .foregroundStyle(model.isPurposefulChatActive ? .orange : .green)
                }
                .buttonStyle(.plain)
                .help(model.isPurposefulChatActive ? "点击停止聊天" : "生成并发送开场问候，开始有目的的聊天")
                Menu {
                    Button {
                        model.automationMode = 0
                    } label: {
                        Label("只给建议", systemImage: model.automationMode == 0 ? "checkmark" : "lightbulb")
                    }
                    Button {
                        model.automationMode = 1
                    } label: {
                        Label("自动填入", systemImage: model.automationMode == 1 ? "checkmark" : "text.cursor")
                    }
                    Button {
                        showingAutoSendConfirmation = true
                    } label: {
                        Label("自动发送", systemImage: model.automationMode == 2 ? "checkmark" : "paperplane")
                    }
                } label: {
                    Label(automationModeTitle, systemImage: model.automationMode == 2 ? "paperplane.fill" : "switch.2")
                        .foregroundStyle(model.automationMode == 2 ? .orange : .secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button { model.toggleMessageMonitoring() } label: {
                    Label(
                        model.autoReadEnabled ? "监听中" : "监听关闭",
                        systemImage: model.autoReadEnabled ? "dot.radiowaves.left.and.right" : "pause.circle"
                    )
                    .foregroundStyle(model.autoReadEnabled ? .green : .secondary)
                }
                .buttonStyle(.plain)
                .help(model.autoReadEnabled ? "关闭微信新消息监听" : "开启微信新消息监听")
                Button { HistoryWindowController.shared.show(model: model) } label: {
                    Label("历史对话", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.plain)
                .help("查看 OCR 识别内容和对话历史")
                Button { Task { await model.loadContextFromClipboard() } } label: {
                    Label("粘贴上下文", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.plain)
                .disabled(model.isLoading)
                Button { model.isExpanded = true } label: {
                    Label("手动输入", systemImage: "square.and.pencil")
                }
                .buttonStyle(.plain)
                Button { showingClearConfirmation = true } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .help("清除对话历史")
                .disabled(model.context.isEmpty && model.suggestions.isEmpty)
                Button { Task { await model.generate() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                Button { SettingsWindowController.shared.show(model: model) } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .help("设置 API")
                Button { model.isExpanded.toggle() } label: {
                    Image(systemName: model.isExpanded ? "chevron.down" : "chevron.up")
                }
                .buttonStyle(.plain)
                Button { NSApp.terminate(nil) } label: {
                    Image(systemName: "power")
                }
                .buttonStyle(.plain)
                .help("退出")
                Image(systemName: "arrow.left.and.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .help("拖动窗口左右边缘调整宽度")
            }
            .foregroundStyle(.secondary)

            if model.isExpanded {
                TextEditor(text: $model.context)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
                    .frame(height: 72)
                HStack {
                    Text("输入或修改最近对话")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { Task { await model.generate() } } label: {
                        Label("生成回复", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)
                    .disabled(model.context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isLoading)
                }
            }

            if let error = model.errorMessage {
                Text(error).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }

            if shouldShowOCRPreview {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(ocrPreviewLines.enumerated()), id: \.offset) { _, line in
                            VStack(alignment: .leading, spacing: 5) {
                                Label(line.speaker, systemImage: line.speaker == "我" ? "person.fill" : "bubble.left.fill")
                                    .font(.caption2)
                                    .foregroundStyle(line.speaker == "我" ? .green : .orange)
                                Text(line.text)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                            }
                            .padding(10)
                            .frame(minWidth: 205, maxWidth: 320, minHeight: 76, maxHeight: 76, alignment: .topLeading)
                            .background(
                                line.speaker == "我" ? Color.green.opacity(0.10) : Color.orange.opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.07)))
                        }
                    }
                }
            } else if model.suggestions.isEmpty && !model.isLoading {
                HStack(spacing: 6) {
                    Text("复制最近对话")
                    Image(systemName: "arrow.right")
                    Text("粘贴上下文")
                    Image(systemName: "arrow.right")
                    Text("生成 3 条回复")
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 54)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.suggestions) { item in
                            Button { model.choose(item) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.tone).font(.caption2).foregroundStyle(.green)
                                    Text(item.text).font(.system(size: 13)).foregroundStyle(.primary).lineLimit(2)
                                }
                                .padding(10)
                                .frame(minWidth: 205, maxWidth: 320, minHeight: 76, maxHeight: 76, alignment: .topLeading)
                                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.14)))
        .overlay(alignment: .trailing) {
            HorizontalResizeHandle()
                .frame(width: 14)
                .padding(.vertical, 18)
                .help("按住并左右拖动调整窗口宽度")
        }
        .padding(8)
        .preferredColorScheme(.dark)
        .alert("清除对话历史？", isPresented: $showingClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { model.clearConversation() }
        } message: {
            Text("已保存的聊天上下文和当前候选回复将被清除。")
        }
        .alert("开启自动发送？", isPresented: $showingAutoSendConfirmation) {
            Button("取消", role: .cancel) {}
            Button("开启", role: .destructive) { model.automationMode = 2 }
        } message: {
            Text("生成后第一条候选会自动填入并发送到当前微信聊天。请确认联系人、发送快捷键和回复内容设置。")
        }
        .alert("🎉 聊天目标已达成", isPresented: $model.showingGoalAchieved) {
            Button("知道了") {}
        } message: {
            Text(model.goalAchievementMessage + "\n\n消息监听已自动关闭，不会继续生成或发送回复。")
        }
        .alert("自动聊天已停止", isPresented: $model.showingAutoStop) {
            Button("知道了") {}
        } message: {
            Text(model.autoStopMessage + "\n\n重新开启监听会开始新的会话并重新计数。")
        }
        .alert("开始有目的的聊天？", isPresented: $showingStartChatConfirmation) {
            Button("取消", role: .cancel) {}
            Button("AI 生成并开始") { Task { await model.startPurposefulChat() } }
        } message: {
            Text("AI 会结合当前对象的聊天目的、双方人设、背景和历史记录生成第一句问候，按发送前倒计时发送，然后开启监听。")
        }
        .alert("新建聊天对象", isPresented: $showingNewProfile) {
            TextField("对象名称，例如：小王", text: $newProfileName)
            Button("取消", role: .cancel) {}
            Button("创建") { model.createChatProfile(named: newProfileName) }
        } message: {
            Text("会复制当前提示词作为新对象的初始设置，之后可以独立修改。")
        }
    }
}

private struct HorizontalResizeHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> ResizeHandleView { ResizeHandleView() }
    func updateNSView(_ nsView: ResizeHandleView, context: Context) {}
}

private final class ResizeHandleView: NSView {
    private var initialMouseX: CGFloat = 0
    private var initialFrame = NSRect.zero

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        initialMouseX = NSEvent.mouseLocation.x
        initialFrame = window.frame
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let delta = NSEvent.mouseLocation.x - initialMouseX
        let width = min(max(initialFrame.width + delta, 520), 1400)
        window.setFrame(
            NSRect(x: initialFrame.minX, y: initialFrame.minY, width: width, height: initialFrame.height),
            display: true
        )
    }
}

struct ConversationHistoryView: View {
    @ObservedObject var model: AssistantModel

    private var latestOCREntryID: UUID? {
        model.conversationHistory.last(where: { $0.source == "OCR 自动识别" })?.id
    }

    private func chatLines(from text: String) -> [(speaker: String, text: String)] {
        text.split(separator: "\n").map { rawLine in
            let line = String(rawLine)
            for speaker in ["我", "对方", "记录"] {
                let prefix = "\(speaker)："
                if line.hasPrefix(prefix) { return (speaker, String(line.dropFirst(prefix.count))) }
            }
            return ("记录", line)
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.11, blue: 0.12), Color(red: 0.055, green: 0.06, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("历史对话").font(.system(size: 22, weight: .bold))
                        Text("OCR 合并结果与剪贴板导入记录，仅保存在本机")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(model.conversationHistory.count) 条")
                        .font(.caption).foregroundStyle(.green)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.green.opacity(0.12), in: Capsule())
                }

                if model.conversationHistory.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 34))
                            .foregroundStyle(.tertiary)
                        Text("暂无对话历史")
                            .font(.system(size: 15, weight: .semibold))
                        Text("OCR 或粘贴上下文后会显示在这里")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(model.conversationHistory.reversed()) { entry in
                                VStack(alignment: .leading, spacing: 9) {
                                    HStack {
                                        Label(entry.source, systemImage: entry.source.contains("OCR") ? "viewfinder" : "doc.on.clipboard")
                                            .font(.caption).foregroundStyle(.green)
                                        if entry.id == latestOCREntryID {
                                            Text("最新识别")
                                                .font(.caption2).fontWeight(.semibold)
                                                .foregroundStyle(.orange)
                                                .padding(.horizontal, 7).padding(.vertical, 3)
                                                .background(.orange.opacity(0.12), in: Capsule())
                                        }
                                        Spacer()
                                        Text(entry.createdAt.formatted(date: .abbreviated, time: .standard))
                                            .font(.caption2).foregroundStyle(.tertiary)
                                    }
                                    ForEach(Array(chatLines(from: entry.text).reversed().enumerated()), id: \.offset) { _, line in
                                        HStack {
                                            if line.speaker == "我" { Spacer(minLength: 80) }
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(line.speaker)
                                                    .font(.caption2)
                                                    .foregroundStyle(line.speaker == "我" ? .green : .secondary)
                                                Text(line.text)
                                                    .font(.system(size: 13))
                                                    .textSelection(.enabled)
                                            }
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 8)
                                            .background(
                                                line.speaker == "我" ? Color.green.opacity(0.16) : Color.white.opacity(0.07),
                                                in: RoundedRectangle(cornerRadius: 10)
                                            )
                                            if line.speaker != "我" { Spacer(minLength: 80) }
                                        }
                                    }
                                }
                                .padding(14)
                                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.08)))
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
        .frame(minWidth: 560, minHeight: 460)
        .preferredColorScheme(.dark)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AssistantModel

    private var providerBinding: Binding<String> {
        Binding(
            get: { model.provider },
            set: { model.selectProvider($0) }
        )
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.11, blue: 0.12), Color(red: 0.055, green: 0.06, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.green)
                            .frame(width: 42, height: 42)
                            .background(.green.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("微信 AI 回复助手")
                                .font(.system(size: 21, weight: .bold))
                            Text("配置模型、自动化和个性化回复策略")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label("自动保存", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.green.opacity(0.10), in: Capsule())
                    }

                    SettingsCard(title: "聊天对象", subtitle: "每个对象拥有独立的目的、人设、背景和提示词", icon: "person.crop.circle.badge.checkmark") {
                        HStack {
                            Text("当前对象").font(.system(size: 13, weight: .medium))
                            Spacer()
                            Menu(model.currentChatProfileName) {
                                ForEach(model.chatProfiles) { profile in
                                    Button(profile.name) { model.selectChatProfile(profile.id) }
                                }
                            }
                            .menuStyle(.borderlessButton)
                            if model.chatProfiles.count > 1 {
                                Button(role: .destructive) { model.deleteCurrentChatProfile() } label: {
                                    Label("删除当前对象", systemImage: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                            }
                        }
                        Text("新建对象请使用悬浮窗顶部的对象菜单。切换前会自动保存当前设置。")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    SettingsCard(title: "模型服务", subtitle: "连接 OpenAI、火山方舟或兼容接口", icon: "cpu") {
                        Picker("模型服务", selection: providerBinding) {
                            Text("OpenAI").tag("openai")
                            Text("火山引擎方舟").tag("volcengine")
                            Text("自定义接口").tag("custom")
                        }
                        .pickerStyle(.segmented)
                        SettingsField(title: "接口地址", placeholder: "https://api.openai.com/v1", text: $model.apiBaseURL)
                        SettingsSecureField(title: "API Key", placeholder: "仅保存在本机", text: $model.apiKey)
                        SettingsField(title: "模型 / Endpoint ID", placeholder: "gpt-4.1-mini 或 ep-…", text: $model.modelName)
                        if model.provider == "volcengine" {
                            Label("只填写 Key 本身，不要包含 export、ARK_API_KEY= 或引号。", systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    SettingsCard(title: "自动化", subtitle: "控制监听、等待和发送行为", icon: "bolt.fill") {
                        Picker("自动化程度", selection: $model.automationMode) {
                            Text("只给建议").tag(0)
                            Text("自动填入").tag(1)
                            Text("自动发送").tag(2)
                        }
                        .pickerStyle(.segmented)

                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("监听微信新消息").font(.system(size: 13, weight: .medium))
                                Text("OCR 内容会发送到你配置的模型服务").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $model.autoReadEnabled).labelsHidden().toggleStyle(.switch).tint(.green)
                        }

                        HStack(spacing: 14) {
                            Text("无新消息等待").font(.system(size: 13, weight: .medium))
                            Spacer()
                            Stepper("最短 \(model.replyDelayMinimum) 秒", value: $model.replyDelayMinimum, in: 1...120)
                            Text("至").foregroundStyle(.secondary)
                            Stepper("最长 \(model.replyDelayMaximum) 秒", value: $model.replyDelayMaximum, in: 1...120)
                        }
                        .disabled(!model.autoReadEnabled)
                        .onChange(of: model.replyDelayMinimum) { value in
                            if value > model.replyDelayMaximum { model.replyDelayMaximum = value }
                        }
                        .onChange(of: model.replyDelayMaximum) { value in
                            if value < model.replyDelayMinimum { model.replyDelayMinimum = value }
                        }

                        HStack(spacing: 14) {
                            Text("发送前等待").font(.system(size: 13, weight: .medium))
                            Spacer()
                            Stepper("最短 \(model.sendDelayMinimum) 秒", value: $model.sendDelayMinimum, in: 0...120)
                            Text("至").foregroundStyle(.secondary)
                            Stepper("最长 \(model.sendDelayMaximum) 秒", value: $model.sendDelayMaximum, in: 0...120)
                        }
                        .disabled(model.automationMode != 2)
                        .onChange(of: model.sendDelayMinimum) { value in
                            if value > model.sendDelayMaximum { model.sendDelayMaximum = value }
                        }
                        .onChange(of: model.sendDelayMaximum) { value in
                            if value < model.sendDelayMinimum { model.sendDelayMinimum = value }
                        }

                        if model.automationMode == 2 {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("自动发送会代表你向当前联系人发出第一条候选", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundStyle(.orange)
                                Picker("发送快捷键", selection: $model.sendShortcut) {
                                    Text("智能兼容").tag("smart")
                                    Text("Enter").tag("return")
                                    Text("⌘ Enter").tag("commandReturn")
                                }
                                .pickerStyle(.segmented)
                            }
                        }

                        Divider().overlay(.white.opacity(0.08))
                        Text("停止条件（任一条件先达到即停止）")
                            .font(.system(size: 13, weight: .semibold))
                        HStack {
                            Toggle("限制总轮次", isOn: $model.limitByTurns).toggleStyle(.switch).tint(.green)
                            Spacer()
                            Stepper("\(model.maximumAutoChatTurns) 轮", value: $model.maximumAutoChatTurns, in: 1...200)
                                .disabled(!model.limitByTurns)
                        }
                        HStack {
                            Toggle("限制总时间", isOn: $model.limitByDuration).toggleStyle(.switch).tint(.green)
                            Spacer()
                            Stepper("\(model.maximumAutoChatMinutes) 分钟", value: $model.maximumAutoChatMinutes, in: 1...480)
                                .disabled(!model.limitByDuration)
                        }
                        HStack {
                            Toggle("对方未回复时暂停", isOn: $model.pauseWhenUnanswered).toggleStyle(.switch).tint(.green)
                            Spacer()
                            Stepper("连续 \(model.maximumUnansweredMessages) 条", value: $model.maximumUnansweredMessages, in: 1...20)
                                .disabled(!model.pauseWhenUnanswered)
                        }
                        if model.autoReadEnabled {
                            Label("已处理 \(model.autoChatTurnCount) 轮 · 待回复 \(model.consecutiveUnansweredMessages) 条", systemImage: "chart.bar.fill")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    SettingsCard(title: "对话策略", subtitle: "告诉 AI 你是谁、对方是谁，以及这次想达成什么", icon: "person.2.fill") {
                        SettingsEditor(title: "开场补充要求", hint: "AI 会结合历史和其他设置生成第一句问候", text: $model.openingMessage, height: 64)
                        SettingsEditor(title: "聊天目的", text: $model.chatGoal, height: 64)
                        HStack(alignment: .top, spacing: 12) {
                            SettingsEditor(title: "我的人设", text: $model.selfPersona, height: 84)
                            SettingsEditor(title: "对方人设", text: $model.otherPersona, height: 84)
                        }
                        SettingsEditor(title: "背景信息", hint: "关系背景、前因后果、时间地点或其他隐藏事实", text: $model.conversationBackground, height: 82)
                    }

                    SettingsCard(title: "回复提示词", subtitle: "控制回复风格、长度和边界", icon: "text.bubble.fill") {
                        SettingsEditor(title: "助手规则", text: $model.systemPersona, height: 84)
                        SettingsEditor(title: "回复要求", text: $model.replyInstructions, height: 96)
                    }

                    Text("所有设置会自动保存在本机。聊天内容只会发送到你选择的模型服务。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 8)
                }
                .padding(24)
            }
        }
        .frame(width: 760, height: 820)
        .preferredColorScheme(.dark)
        .onChange(of: model.openingMessage) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.chatGoal) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.selfPersona) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.otherPersona) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.conversationBackground) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.systemPersona) { _ in model.saveCurrentChatProfile() }
        .onChange(of: model.replyInstructions) { _ in model.saveCurrentChatProfile() }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
                    .frame(width: 30, height: 30)
                    .background(.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(17)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.09)))
    }
}

private struct SettingsField: View {
    let title: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.08)))
        }
    }
}

private struct SettingsSecureField: View {
    let title: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            SecureField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.08)))
        }
    }
}

private struct SettingsEditor: View {
    let title: String
    var hint: String? = nil
    @Binding var text: String
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if let hint { Text(hint).font(.caption2).foregroundStyle(.tertiary) }
            }
            TextEditor(text: $text)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .padding(7)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background(.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.08)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
