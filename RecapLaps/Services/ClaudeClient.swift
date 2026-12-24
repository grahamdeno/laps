import Foundation

enum ClaudeError: Error, Equatable {
    case noKey
    case badResponse
    /// Claude answered but declined, or stopped before writing any text (0.8.1). `reason` is Claude's stop reason.
    case noText(reason: String)
    case http(status: Int, message: String)

    var userMessage: String {
        switch self {
        case .noKey:
            return "Add your Claude key in Settings to get briefs."
        case .badResponse:
            return "Claude sent something unexpected. Try again."
        case .noText(let reason):
            switch reason {
            case "refusal": return "Claude declined to write this one. Try again, or switch the model in Settings."
            case "max_tokens": return "Claude ran out of room before writing. Try again."
            default: return "Claude sent back no text (\(reason)). Try again."
            }
        case .http(let status, let message):
            switch status {
            case 401, 403: return "Claude refused the key. Check it in Settings."
            case 429: return "Too many requests right now. Try again in a minute."
            case 500...599: return "Claude is busy. Try again."
            default: return message.isEmpty ? "Claude returned error \(status)." : message
            }
        }
    }
}

/// Talks to Anthropic only. Sends meeting text, and from 0.4 the user's meeting photos, nothing else.
struct ClaudeClient {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2023-06-01"

    var apiKey: String
    var model: String

    /// Nil when no key is saved: nothing is sent without one.
    /// `deep` is for the summary and Ask, which use Opus when that setting is on.
    static func current(deep: Bool = false) -> ClaudeClient? {
        guard let key = Keychain.readAPIKey() else { return nil }
        return ClaudeClient(apiKey: key, model: model(deep: deep).rawValue)
    }

    static func model(deep: Bool) -> BriefModel {
        deep && AppSettings.opusForSummaries ? .deep : AppSettings.model
    }

    static func nonEmpty(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "none" : s
    }

    func makeRequest(_ brief: BriefRequest) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        let cache: [String: Any] = brief.cacheForAnHour ? ["type": "ephemeral", "ttl": "1h"] : ["type": "ephemeral"]
        var content: [[String: Any]] = [
            ["type": "text", "text": Self.nonEmpty(brief.meetingSoFar), "cache_control": cache],
        ]
        for image in brief.images {
            content.append(["type": "text", "text": image.label])
            switch image.mediaType {
            case "application/pdf":
                // A PDF the user added during the meeting (0.9.2): Claude reads it as a document.
                content.append(["type": "document", "source": ["type": "base64", "media_type": "application/pdf",
                                                               "data": image.jpeg.base64EncodedString()]])
            case "text/plain":
                content.append(["type": "text", "text": Self.nonEmpty(String(decoding: image.jpeg, as: UTF8.self))])
            default:
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                                            "data": image.jpeg.base64EncodedString()]])
            }
        }
        content.append(["type": "text", "text": Self.nonEmpty(brief.ask)])
        let body: [String: Any] = [
            "model": model,
            "max_tokens": brief.maxTokens,
            "system": [
                ["type": "text", "text": Self.nonEmpty(brief.instructions)] as [String: Any],
                ["type": "text", "text": Self.nonEmpty(brief.background),
                 "cache_control": cache] as [String: Any],
            ] as [[String: Any]],
            "messages": [
                [
                    "role": "user",
                    "content": content,
                ] as [String: Any],
            ] as [[String: Any]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private struct Reply: Decodable {
        struct Block: Decodable {
            let type: String
            let text: String?
        }
        let content: [Block]?
        let stop_reason: String?
    }

    private struct APIErrorBody: Decodable {
        struct Inner: Decodable { let message: String? }
        let error: Inner?
    }

    static func decode(data: Data, status: Int, mustBeComplete: Bool = false) throws -> String {
        guard status == 200 else {
            let message = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.error?.message ?? ""
            throw ClaudeError.http(status: status, message: message)
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ClaudeError.badResponse }
        let text = (reply.content ?? []).filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ClaudeError.noText(reason: reply.stop_reason ?? "unknown")
        }
        if mustBeComplete, reply.stop_reason == "max_tokens" { throw ClaudeError.noText(reason: "max_tokens") }
        return text
    }

    func send(_ brief: BriefRequest) async throws -> String {
        let request = try makeRequest(brief)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeError.badResponse }
        return try Self.decode(data: data, status: http.statusCode, mustBeComplete: brief.mustBeComplete)
    }

    // MARK: Talk it through (0.9): a conversation with tools the app runs on the device

    /// One turn: the system text, the conversation so far and the tools. Returns Claude's content blocks (text and
    /// tool_use) as JSON objects, and why it stopped. Nothing but Anthropic is contacted.
    func converse(system: String, messages: [[String: Any]], tools: [[String: Any]], maxTokens: Int = 2000)
        async throws -> (content: [[String: Any]], stop: String) {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": [["type": "text", "text": Self.nonEmpty(system), "cache_control": ["type": "ephemeral"]] as [String: Any]],
            "messages": messages,
            "tools": tools,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeError.badResponse }
        return try Self.decodeTurn(data: data, status: http.statusCode)
    }

    static func decodeTurn(data: Data, status: Int) throws -> (content: [[String: Any]], stop: String) {
        guard status == 200 else {
            let message = (try? JSONDecoder().decode(APIErrorBody.self, from: data))?.error?.message ?? ""
            throw ClaudeError.http(status: status, message: message)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = obj["content"] as? [[String: Any]] else { throw ClaudeError.badResponse }
        return (content, obj["stop_reason"] as? String ?? "unknown")
    }

    static func message(for error: Error) -> String {
        if let e = error as? ClaudeError { return e.userMessage }
        if (error as? URLError)?.code == .notConnectedToInternet { return "No internet connection. Try again." }
        if (error as? URLError)?.code == .timedOut { return "Claude took too long. Try again." }
        return "Could not reach Claude. Try again."
    }
}
