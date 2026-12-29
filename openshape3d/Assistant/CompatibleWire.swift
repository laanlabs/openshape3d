//
//  CompatibleWire.swift
//  openshape3d
//
//  A fourth way to run the built-in assistant (#203): any server that speaks
//  OpenAI's Chat Completions format. That is what Mistral, DeepSeek,
//  OpenRouter and the local model runners (Ollama, LM Studio, llama.cpp)
//  have in common. The person gives the server's address, the model's name as
//  that server lists it, and a key when the server wants one.
//
//  `POST <address>/chat/completions` with `stream: true`, read as server-sent
//  events. Pure values, unit-tested without a network
//  (`AssistantCompatibleTests`).
//
//  Only what the format's many implementations agree on is used: messages,
//  function tools, streamed deltas. Two things some servers refuse are
//  dropped when one says so (`AssistantProvider.adjust`): the request for a
//  token count, and pictures.
//

import Foundation

/// Where a person's own server is and which of its models to use.
nonisolated struct CompatibleEndpoint: Equatable, Sendable {
    /// The address as accepted, e.g. `https://openrouter.ai/api/v1`.
    var address: String
    var model: String

    /// The server's name for sentences: its host.
    var host: String { URL(string: address)?.host ?? address }

    /// Who the key belongs to: scheme, host and port. A key saved for one
    /// origin is never sent to another.
    var origin: String {
        guard let url = URL(string: address) else { return address }
        // As a browser reads it: case does not matter, and a scheme's usual port is no port.
        let scheme = (url.scheme ?? "").lowercased()
        let usual = scheme == "https" ? 443 : 80
        let port = url.port.flatMap { $0 == usual ? nil : ":\($0)" } ?? ""
        return scheme + "://" + (url.host ?? "").lowercased() + port
    }

    /// Where requests go.
    var requestURL: URL? { URL(string: address).map(CompatibleWire.endpoint(base:)) }

    // MARK: Checking what was typed

    enum Problem: Error, Equatable {
        case notAnAddress, notSecure, carriesCredentials, noModel
    }

    /// The address a person typed, tidied and checked. `https` anywhere;
    /// plain `http` only for a server on this device, since anything sent
    /// over it can be read on the way.
    static func parse(address typed: String, model typedModel: String) -> Result<CompatibleEndpoint, Problem> {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.query == nil, parts.fragment == nil else { return .failure(.notAnAddress) }
        guard parts.user == nil, parts.password == nil else { return .failure(.carriesCredentials) }
        switch scheme {
        case "https": break
        case "http": guard isThisDevice(host) else { return .failure(.notSecure) }
        default: return .failure(.notAnAddress)
        }
        let model = typedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, model.count <= 200 else { return .failure(.noModel) }
        return .success(CompatibleEndpoint(address: text, model: model))
    }

    static func isThisDevice(_ host: String) -> Bool {
        host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    /// The key to keep when the form is saved. A key typed now wins. An empty
    /// field keeps the saved key only while the server is the same one;
    /// pointing the assistant at another server drops it.
    static func keyToKeep(typed: String, saved: String?, from old: CompatibleEndpoint?, to new: CompatibleEndpoint) -> String? {
        if !typed.isEmpty { return typed }
        guard let saved, let old, old.origin == new.origin else { return nil }
        return saved
    }

    // MARK: Where it is kept

    private static let addressKey = "assistant.compatible.address"
    private static let modelKey = "assistant.compatible.model"

    /// The saved endpoint. The address and model name are settings, not
    /// secrets; the key is in the Keychain (`AssistantKeyStore`).
    static func load(_ defaults: UserDefaults = .standard) -> CompatibleEndpoint? {
        guard let address = defaults.string(forKey: addressKey), let model = defaults.string(forKey: modelKey),
              case .success(let endpoint) = parse(address: address, model: model) else { return nil }
        return endpoint
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(address, forKey: Self.addressKey)
        defaults.set(model, forKey: Self.modelKey)
    }

    static func remove(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: addressKey)
        defaults.removeObject(forKey: modelKey)
    }
}

nonisolated enum CompatibleWire {

    /// `<base>/chat/completions`. An address with no path gets the usual
    /// `/v1`; one that already ends in the full path is used as it is.
    static func endpoint(base: URL) -> URL {
        var text = base.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/chat/completions") { return URL(string: text) ?? base }
        if base.path.isEmpty || base.path == "/" { text += "/v1" }
        return URL(string: text + "/chat/completions") ?? base
    }

    // MARK: - Request

    static func tools(fromMCP mcpTools: [[String: Any]]) -> [[String: Any]] {
        mcpTools.compactMap { tool in
            guard let name = tool["name"] as? String, name == AnthropicWire.toolName,
                  let description = tool["description"] as? String,
                  let schema = tool["inputSchema"] as? [String: Any] else { return nil }
            return ["type": "function",
                    "function": ["name": name, "description": description, "parameters": schema] as [String: Any]]
        }
    }

    static let pictureLead = "The picture asked for above."
    static let pictureWithheld = "(A picture was made here, but this model's server does not accept pictures, "
        + "so it was not sent. Work from the numbers instead.)"

    static func requestBody(model: AssistantModel, system: String, tools: [[String: Any]],
                            messages: [[String: Any]], options: AssistantRequestOptions) -> [String: Any] {
        var sent: [[String: Any]] = [["role": "system", "content": system]]
        for message in messages {
            if options.withoutPictures, carriesPicture(message) {
                sent.append(["role": "user", "content": pictureWithheld])
            } else {
                sent.append(message)
            }
        }
        var body: [String: Any] = ["model": model.id, "messages": sent, "stream": true]
        if !tools.isEmpty { body["tools"] = tools }
        if !options.withoutUsage { body["stream_options"] = ["include_usage": true] }
        return body
    }

    /// No key, no header: a local server usually wants none.
    static func headers(apiKey: String) -> [String: String] {
        var headers = ["content-type": "application/json", "accept": "text/event-stream"]
        if !apiKey.isEmpty { headers["authorization"] = "Bearer " + apiKey }
        return headers
    }

    // MARK: - Conversation shapes

    static func appendUserText(_ text: String, to messages: inout [[String: Any]]) {
        messages.append(["role": "user", "content": text])
    }

    /// Take back the person's last message when nothing answered it. A
    /// message that carries a picture for the model is not theirs and stays.
    static func removePendingUserText(from messages: inout [[String: Any]]) {
        if let last = messages.last, last["role"] as? String == "user", last["content"] is String {
            messages.removeLast()
        }
    }

    static func carriesPicture(_ message: [String: Any]) -> Bool {
        (message["content"] as? [[String: Any]] ?? []).contains { $0["type"] as? String == "image_url" }
    }

    /// The answers to one reply's calls: a `tool` message each, in order,
    /// then one user message with any pictures, since a tool message holds
    /// only text.
    static func toolResults(_ results: [(call: AssistantToolCall, content: [AssistantToolContent], isError: Bool)])
        -> [[String: Any]] {
        var messages: [[String: Any]] = []
        var pictures: [[String: Any]] = []
        for result in results {
            var texts: [String] = []
            var hasPicture = false
            for piece in result.content {
                switch piece {
                case .text(let text):
                    if !text.isEmpty { texts.append(text) }
                case let .image(mediaType, base64):
                    hasPicture = true
                    pictures.append(["type": "image_url",
                                     "image_url": ["url": "data:\(mediaType);base64,\(base64)"]])
                }
            }
            var text = texts.joined(separator: "\n")
            if text.isEmpty { text = hasPicture ? "The picture follows in the next message." : "Done." }
            if result.isError, !OpenAIWire.looksLikeJSONObject(text) { text = "Error: " + text }
            messages.append(["role": "tool", "tool_call_id": result.call.id, "content": text])
        }
        if !pictures.isEmpty {
            messages.append(["role": "user",
                             "content": [["type": "text", "text": pictureLead] as [String: Any]] + pictures])
        }
        return messages
    }

    // MARK: - Errors

    /// The server's own words for a failure, wherever it put them:
    /// `{"error": {"message"}}`, `{"error": "…"}`, `{"message"}` or `{"detail"}`.
    static func detail(in body: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return "" }
        let found = (object["error"] as? [String: Any])?["message"] as? String
            ?? object["error"] as? String ?? object["message"] as? String ?? object["detail"] as? String ?? ""
        return String(found.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
    }

    static func errorMessage(status: Int, body: Data, host: String) -> String {
        let detail = Self.detail(in: body)
        func with(_ lead: String) -> String { detail.isEmpty ? lead : lead + " (" + detail + ")" }
        switch status {
        case 401:
            return with(L("\(host) did not accept this API key. Check the key in the assistant's settings."))
        case 403:
            return with(L("This key is not allowed to do that."))
        case 404:
            return with(L("\(host) has no such model or address. Check the server address and the model name."))
        case 413:
            return L("The conversation has grown too large to send. Start a new chat.")
        case 429:
            return with(L("The key's rate limit was reached. Wait a moment and send again."))
        case 500...599:
            return with(L("\(host) is busy or had a problem. Try again in a moment."))
        default:
            return detail.isEmpty ? L("The request failed (HTTP \(status)).") : detail
        }
    }

    static func isWorthRetrying(status: Int) -> Bool {
        status == 500 || status == 502 || status == 503 || status == 504
    }

    /// Whether the server refused the request shape itself, not the key, the
    /// model's name or the rate.
    static func refusedTheRequest(status: Int) -> Bool {
        status == 400 || status == 415 || status == 422
    }

    static func isAboutUsageOption(status: Int, body: Data) -> Bool {
        refusedTheRequest(status: status) && String(decoding: body, as: UTF8.self).contains("stream_options")
    }
}

// MARK: - A streamed reply, put back together

/// Feed it the `data:` payload of each server-sent event. Each is a chunk
/// with `choices[0].delta`: a piece of text, or pieces of tool calls keyed by
/// `index` whose `arguments` arrive as fragments of one JSON text. The chunk
/// that carries `finish_reason` ends the reply; `[DONE]` closes the stream.
nonisolated struct CompatibleStream {

    private struct PartialCall {
        var id = ""
        var name = ""
        var arguments = ""
    }

    private var text = ""
    private var calls: [Int: PartialCall] = [:]
    private var finishReason: String?
    private var sawDone = false
    private var tokensIn = 0
    private var tokensOut = 0
    private(set) var failure: String?

    mutating func consume(data payload: String) -> AssistantStreamUpdate {
        if payload.trimmingCharacters(in: .whitespaces) == "[DONE]" {
            sawDone = true
            return .nothing
        }
        guard let bytes = payload.data(using: .utf8),
              let chunk = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return .nothing }

        if !(chunk["choices"] is [Any]), chunk["error"] != nil, !(chunk["error"] is NSNull) {
            let message = CompatibleWire.detail(in: bytes)
            failure = message.isEmpty ? L("The reply was interrupted.") : message
            return .failed(failure ?? "")
        }
        if let usage = chunk["usage"] as? [String: Any] {
            tokensIn = (usage["prompt_tokens"] as? NSNumber)?.intValue ?? tokensIn
            tokensOut = (usage["completion_tokens"] as? NSNumber)?.intValue ?? tokensOut
        }
        guard let choice = (chunk["choices"] as? [[String: Any]])?.first else { return .nothing }
        if let reason = choice["finish_reason"] as? String, !reason.isEmpty { finishReason = reason }
        let delta = choice["delta"] as? [String: Any] ?? [:]

        var update = AssistantStreamUpdate.nothing
        for (position, piece) in (delta["tool_calls"] as? [[String: Any]] ?? []).enumerated() {
            let index = (piece["index"] as? NSNumber)?.intValue ?? position
            let isNew = calls[index] == nil
            var call = calls[index] ?? PartialCall()
            let function = piece["function"] as? [String: Any] ?? [:]
            if let id = piece["id"] as? String, !id.isEmpty { call.id = id }
            if let name = function["name"] as? String, !name.isEmpty { call.name = name }
            call.arguments += function["arguments"] as? String ?? ""
            calls[index] = call
            if isNew { update = .toolStarted(name: call.name) }
        }
        // Text is kept even when it shares a chunk with the start of a call;
        // only one thing can be reported, and the call is the news.
        if let piece = delta["content"] as? String, !piece.isEmpty {
            text += piece
            if case .toolStarted = update { return update }
            return .text(piece)
        }
        if case .toolStarted = update { return update }
        // Models that think aloud send it apart from the answer; it is not kept.
        for key in ["reasoning_content", "reasoning"] {
            if let thought = delta[key] as? String, !thought.isEmpty { return .thinking }
        }
        return .nothing
    }

    /// The connection closed before the reply said how it ended.
    var endedMidReply: Bool { finishReason == nil && !sawDone }

    var reply: AssistantReply {
        var toolCalls: [AssistantToolCall] = []
        var echoed: [[String: Any]] = []
        for index in calls.keys.sorted() {
            guard let partial = calls[index] else { continue }
            let id = partial.id.isEmpty ? "call_\(index)" : partial.id
            let raw = partial.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
            var input: [String: Any] = [:]
            var invalid: String?
            if raw.isEmpty {
                input = [:]
            } else if let bytes = raw.data(using: .utf8),
                      let parsed = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] {
                input = parsed
            } else {
                invalid = raw
            }
            toolCalls.append(AssistantToolCall(id: id, name: partial.name, input: input, invalidInput: invalid))
            // What goes back must be JSON text: a strict server refuses a
            // conversation that holds half a call. The call's answer says what was wrong.
            echoed.append(["id": id, "type": "function",
                           "function": ["name": partial.name,
                                        "arguments": invalid == nil && !raw.isEmpty ? raw : "{}"] as [String: Any]])
        }

        let outcome: AssistantReply.Outcome
        switch finishReason {
        case "content_filter": outcome = .declined
        case "length": outcome = .cutOff
        default: outcome = toolCalls.isEmpty ? .done : .toolCalls
        }

        var history: [[String: Any]] = []
        if outcome != .declined, !text.isEmpty || !echoed.isEmpty {
            var message: [String: Any] = ["role": "assistant", "content": text.isEmpty ? NSNull() : text as Any]
            if !echoed.isEmpty { message["tool_calls"] = echoed }
            history = [message]
        }
        return AssistantReply(history: history, calls: outcome == .declined ? [] : toolCalls, outcome: outcome,
                              tokensIn: tokensIn, tokensOut: tokensOut)
    }
}
