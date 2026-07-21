import Foundation

struct LLMClient {
    let baseURL: String
    let apiKey: String
    let model: String

    private struct RequestBody: Encodable {
        struct Message: Encodable { let role: String; let content: String }
        let model: String
        let messages: [Message]
        let temperature: Double
        let response_format: ResponseFormat
        struct ResponseFormat: Encodable { let type: String }
    }

    private struct ResponseBody: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    struct ReplyGenerationResult {
        let suggestions: [ReplySuggestion]
        let goalAchieved: Bool
        let goalReason: String
    }

    private struct SuggestionEnvelope: Decodable {
        let suggestions: [ReplySuggestion]
        let goal_achieved: Bool?
        let goal_reason: String?
    }

    func suggestReplies(
        conversation: String,
        persona: String,
        instructions: String,
        chatGoal: String,
        selfPersona: String,
        otherPersona: String,
        background: String
    ) async throws -> ReplyGenerationResult {
        guard let url = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions") else {
            throw ClientError.message("接口地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let cleanKey = normalizedAPIKey(apiKey)
        request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45

        let system = """
        助手规则：
        \(persona.trimmingCharacters(in: .whitespacesAndNewlines))

        聊天目的：
        \(chatGoal.trimmingCharacters(in: .whitespacesAndNewlines))

        我的人设：
        \(selfPersona.trimmingCharacters(in: .whitespacesAndNewlines))

        对方人设：
        \(otherPersona.trimmingCharacters(in: .whitespacesAndNewlines))

        背景信息：
        \(background.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "无额外背景信息" : background.trimmingCharacters(in: .whitespacesAndNewlines))

        回复要求：
        \(instructions.trimmingCharacters(in: .whitespacesAndNewlines))

        对话格式说明：
        聊天记录中“对方：”表示微信左侧气泡，是对方发来的消息；“我：”表示微信右侧气泡，是用户本人已经发出的消息；“记录：”表示无法稳定判断说话人的 OCR 内容。生成回复时只能代表“我”继续回复，不要把“对方：”内容当成用户已经说过的话。

        请同时谨慎判断“聊天目的”是否已经在对话中明确达成。只有出现清楚、可验证的完成信号时才设为 true；不确定时必须为 false。
        如果目标已经达成，不需要继续推动聊天，suggestions 返回空数组。

        必须只输出以下 JSON 格式，不要输出解释或 Markdown：\
        {"goal_achieved":false,"goal_reason":"尚未明确达成的原因","suggestions":[{"tone":"自然","text":"..."},{"tone":"热情","text":"..."},{"tone":"简短","text":"..."}]}
        """
        let body = RequestBody(model: model, messages: [
            .init(role: "system", content: system),
            .init(role: "user", content: conversation)
        ], temperature: 0.7, response_format: .init(type: "json_object"))
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.message("接口没有返回 HTTP 响应") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 {
                throw ClientError.message("认证失败：请在设置中填写火山方舟控制台生成的有效 API Key（只填 Key 本身，不要包含 export、ARK_API_KEY=、Bearer 或引号）")
            }
            let detail = String(data: data, encoding: .utf8) ?? "未知错误"
            throw ClientError.message("接口错误 \(http.statusCode)：\(detail.prefix(180))")
        }
        let result = try JSONDecoder().decode(ResponseBody.self, from: data)
        guard let content = result.choices.first?.message.content,
              let jsonData = content.data(using: .utf8) else { throw ClientError.message("模型没有返回建议") }
        let envelope = try JSONDecoder().decode(SuggestionEnvelope.self, from: jsonData)
        return ReplyGenerationResult(
            suggestions: Array(envelope.suggestions.prefix(3)),
            goalAchieved: envelope.goal_achieved ?? false,
            goalReason: envelope.goal_reason ?? "模型判断聊天目的已经达成"
        )
    }

    private func normalizedAPIKey(_ rawValue: String) -> String {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("export ") {
            value.removeFirst("export ".count)
        }
        if let equals = value.firstIndex(of: "=") {
            let name = value[..<equals].trimmingCharacters(in: .whitespaces)
            if name == "ARK_API_KEY" || name == "OPENAI_API_KEY" {
                value = String(value[value.index(after: equals)...])
            }
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("bearer ") {
            value.removeFirst("bearer ".count)
        }
        return value.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
    }

    enum ClientError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case let .message(text) = self { return text }; return nil }
    }
}
