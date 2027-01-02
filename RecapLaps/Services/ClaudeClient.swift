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
            return "Add your AI key in Settings, then try again."
        case .badResponse:
            return "Claude sent something unexpected. Try again."
        case .noText(let reason):
            switch reason {
            case "refusal": return "Claude declined to write this one. Try again, or switch the model in Settings."
            case "max_tokens": return "The AI ran out of room before it finished. Try again."
            default: return "Claude sent back no text (\(reason)). Try again."
            }
        case .http(let status, let message):
            if let why = Self.account(message) { return why }
            switch status {
            case 401, 403: return "Claude refused the key. Check it in Settings."
            case 429: return "Too many requests right now. Try again in a minute."
            case 500...599: return "Claude is busy. Try again."
            default: return message.isEmpty ? "Claude returned error \(status)." : message
            }
        }
    }

    /// The user's Claude account is what stopped it, not Jonas, the key or the meeting: say so, and what fixes it (0.35).
    static func account(_ message: String) -> String? {
        let m = message.lowercased()
        if m.contains("usage limit") { return "Your Claude account has reached its monthly spending limit. Raise it at platform.claude.com/settings/spend-limits, then try again. Jonas keeps recording without it." }
        if m.contains("credit balance") {
            let own = Keychain.hasOwnKey ? " This device uses a key of its own. In Settings, AI key, you can switch to the one your other devices use." : ""
            return "The prepaid credit on your Claude API account has run out. That\u{2019}s separate from its monthly limit and from a Claude plan." + own + " Add some at platform.claude.com/settings/billing, then try again. Jonas keeps recording without it."
        }
        return nil
    }
}

/// Talks to Anthropic only. Sends meeting text, and from 0.4 the user's meeting photos, nothing else.
struct ClaudeClient {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2023-06-01"
    /// Room for the AI to think, on top of what the answer needs (0.50): its thinking counts toward the same limit, and a big day used all of it before a word was written. Only what's used is paid for.
    static let thinkingRoom = 16_000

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

    /// On every request (0.85): only reports said it before, and other pages came back with "he" and "his".
    static let names = "\n\nCall every person by name or \"they\", never \"he\" or \"she\". Words in quotation marks stay as they were said."

    static func nonEmpty(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "none" : s
    }

    func makeRequest(_ brief: BriefRequest) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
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
        var body: [String: Any] = [
            "model": model,
            "max_tokens": brief.maxTokens + Self.thinkingRoom,
            "system": [
                ["type": "text", "text": Self.nonEmpty(brief.instructions) + Self.names] as [String: Any],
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
        if brief.quick { body.merge(Self.quickly(model)) { _, new in new } }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The least each model will think before it answers. Each one takes it differently, and refuses the others' way.
    static func quickly(_ model: String) -> [String: Any] {
        switch BriefModel(rawValue: model) {
        case .standard: return ["thinking": ["type": "between_tools"], "output_config": ["effort": "medium"]]
        case .fast: return ["thinking": ["type": "disabled"], "output_config": ["effort": "medium"]]
        case .deep: return ["output_config": ["effort": "low"]]
        case nil: return [:]
        }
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

    /// `onText`: hears the reply as it's written, for speaking it (0.9.7). `job`, `meeting`: what it's counted under (0.67); left out, the file it's called from says.
    func send(_ brief: BriefRequest, job: UsageJob? = nil, meeting: UUID? = nil, file: String = #fileID,
              onText: (@MainActor @Sendable (String) -> Void)? = nil) async throws -> String {
        let request = try makeRequest(brief)
        return try await counted(job ?? .from(file), meeting) { meter in
            if let onText {
                let reply = try await Self.stream(request, meter, onText: onText)
                let text = StreamedReply.text(reply.content)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ClaudeError.noText(reason: reply.stop) }
                if brief.mustBeComplete, reply.stop == "max_tokens" { throw ClaudeError.noText(reason: "max_tokens") }
                return text
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw ClaudeError.badResponse }
            meter.tokens = UsageTokens.of(data)
            return try Self.decode(data: data, status: http.statusCode, mustBeComplete: brief.mustBeComplete)
        }
    }

    /// What one call used, filled in as the reply arrives.
    final class Meter: @unchecked Sendable { var tokens: UsageTokens? }

    /// Counts a call whether or not it worked: a reply that was no use is paid for too. `first`: false for the later steps of one question.
    private func counted<T>(_ job: UsageJob, _ meeting: UUID?, first: Bool = true, _ work: (Meter) async throws -> T) async throws -> T {
        let meter = Meter(), own = job.runsByItself || UsageNow.byItself, same = UsageNow.sameAsBefore
        func row(failed: Bool) -> UsageRow {
            let t = meter.tokens ?? UsageTokens(), cost = UsagePrice.micros(t, model: model), n = first ? 1 : 0
            return UsageRow(day: UsageBook.day(Date()), job: job.rawValue, meeting: meeting, times: n, byItself: own ? n : 0, same: same ? n : 0, failed: failed ? 1 : 0,
                            read: t.read, written: t.output, readCost: cost.read, writtenCost: cost.written, sameCost: same ? cost.read + cost.written : 0)
        }
        do {
            let r = try await work(meter)
            await UsageLog.shared.add(row(failed: false))
            return r
        } catch {
            // Stopped by the user before anything came back: nothing to count.
            let stopped = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !stopped || meter.tokens != nil { await UsageLog.shared.add(row(failed: !stopped)) }
            throw error
        }
    }

    // MARK: Talk it through (0.9): a conversation with tools the app runs on the device

    /// One turn: the system text, the conversation so far and the tools. Returns Claude's content blocks (text and
    /// tool_use) as JSON objects, and why it stopped. Nothing but Anthropic is contacted.
    func converse(system: String, messages: [[String: Any]], tools: [[String: Any]], maxTokens: Int = 2000,
                  meeting: UUID? = nil, first: Bool = true, file: String = #fileID,
                  onText: (@MainActor @Sendable (String) -> Void)? = nil)
        async throws -> (content: [[String: Any]], stop: String) {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens + Self.thinkingRoom,
            "system": [["type": "text", "text": Self.nonEmpty(system) + Self.names, "cache_control": ["type": "ephemeral"]] as [String: Any]],
            "messages": messages,
            "tools": tools,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let ready = request
        return try await counted(.from(file), meeting, first: first) { meter in
            if let onText { return try await Self.stream(ready, meter, onText: onText) }
            let (data, response) = try await URLSession.shared.data(for: ready)
            guard let http = response as? HTTPURLResponse else { throw ClaudeError.badResponse }
            meter.tokens = UsageTokens.of(data)
            return try Self.decodeTurn(data: data, status: http.statusCode)
        }
    }

    /// The same request with the reply arriving as it's written.
    private static func stream(_ original: URLRequest, _ meter: Meter, onText: @MainActor @Sendable (String) -> Void)
        async throws -> (content: [[String: Any]], stop: String) {
        var request = original
        var body = (try JSONSerialization.jsonObject(with: original.httpBody ?? Data())) as? [String: Any] ?? [:]
        body["stream"] = true
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeError.badResponse }
        guard http.statusCode == 200 else {
            var data = Data()
            for try await b in bytes {
                data.append(b)
                if data.count > 100_000 { break }
            }
            return try decodeTurn(data: data, status: http.statusCode)
        }
        var reply = StreamedReply()
        for try await line in bytes.lines {
            let text = try reply.take(line)
            meter.tokens = reply.usage
            if let text { await onText(text) }
        }
        return try reply.finished()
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
        if (error as? URLError)?.code == .timedOut { return "The AI took too long. Try again." }
        return "I couldn\u{2019}t reach the AI. Try again."
    }
}

/// Puts a streamed reply back together: the same content blocks the whole reply would have had.
struct StreamedReply {
    private var blocks: [Int: [String: Any]] = [:]
    private var input: [Int: String] = [:]
    private var stop: String?
    /// What it has used so far (0.67). Nil until it says.
    private(set) var usage: UsageTokens?

    /// Reads one line of the stream. Returns new words, if it had any.
    mutating func take(_ line: String) throws -> String? {
        guard line.hasPrefix("data:"),
              let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { return nil }
        if event["message"] != nil || event["usage"] != nil { var u = usage ?? UsageTokens(); u.take(event); usage = u }
        let i = event["index"] as? Int ?? 0
        switch event["type"] as? String {
        case "content_block_start":
            blocks[i] = event["content_block"] as? [String: Any]
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any] else { return nil }
            if let t = delta["text"] as? String {
                blocks[i, default: ["type": "text"]]["text"] = (blocks[i]?["text"] as? String ?? "") + t
                return t
            }
            if let j = delta["partial_json"] as? String { input[i, default: ""] += j }
            // The AI's own thinking goes back exactly as it came, signature and all, or the next request is refused (0.34.1).
            for k in ["thinking", "signature"] {
                if let t = delta[k] as? String { blocks[i, default: ["type": "thinking", "thinking": ""]][k] = (blocks[i]?[k] as? String ?? "") + t }
            }
        case "message_delta":
            if let s = (event["delta"] as? [String: Any])?["stop_reason"] as? String { stop = s }
        case "error":
            let message = (event["error"] as? [String: Any])?["message"] as? String ?? ""
            throw ClaudeError.http(status: 529, message: message)
        default:
            break
        }
        return nil
    }

    /// Throws when the reply stopped arriving partway: half an answer is never kept.
    func finished() throws -> (content: [[String: Any]], stop: String) {
        guard let stop else { throw ClaudeError.badResponse }
        var out: [[String: Any]] = []
        for i in blocks.keys.sorted() {
            guard var b = blocks[i] else { continue }
            if b["type"] as? String == "tool_use" {
                b["input"] = (try? JSONSerialization.jsonObject(with: Data((input[i] ?? "").utf8))) as? [String: Any] ?? [String: Any]()
            }
            // An empty text block can't be sent back.
            if b["type"] as? String == "text", (b["text"] as? String ?? "").isEmpty { continue }
            // Without its signature it means nothing to the AI, and it isn't accepted.
            if b["type"] as? String == "thinking", (b["signature"] as? String ?? "").isEmpty { continue }
            out.append(b)
        }
        return (out, stop)
    }

    static func text(_ content: [[String: Any]]) -> String {
        content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }
}
