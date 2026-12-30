//
//  AssistantCompatibleTests.swift
//  openshape3dTests
//
//  The built-in assistant on a server of the person's own that speaks
//  OpenAI's Chat Completions format (#203): which addresses are accepted,
//  where a key may go, the request, a streamed reply put back together, how
//  tool answers and pictures go back, and what is dropped when a server
//  refuses it. Pure values: no network and no editor.
//

import XCTest
@testable import openshape3d

final class AssistantCompatibleTests: XCTestCase {

    private let mcpTools: [[String: Any]] = [[
        "name": "os3d", "title": "OpenShape 3D", "description": "Everything goes through this tool.",
        "inputSchema": ["type": "object", "properties": ["op": ["type": "string"]], "required": ["op"]],
    ]]
    private let model = AssistantModel(id: "mistral-large-latest", name: "mistral-large-latest", note: "", retriesDeclines: false)

    private func json(_ object: Any) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func endpoint(_ address: String, _ model: String = "m") -> CompatibleEndpoint? {
        try? CompatibleEndpoint.parse(address: address, model: model).get()
    }

    private func problem(_ address: String, _ model: String = "m") -> CompatibleEndpoint.Problem? {
        if case .failure(let problem) = CompatibleEndpoint.parse(address: address, model: model) { return problem }
        return nil
    }

    // MARK: - The address

    func testAddressesThatAreAccepted() {
        XCTAssertEqual(endpoint("  https://openrouter.ai/api/v1/ \n")?.address, "https://openrouter.ai/api/v1")
        XCTAssertEqual(endpoint("https://api.mistral.ai/v1")?.host, "api.mistral.ai")
        XCTAssertEqual(endpoint("http://localhost:11434/v1")?.address, "http://localhost:11434/v1")
        XCTAssertNotNil(endpoint("http://127.0.0.1:1234/v1"))
        XCTAssertEqual(endpoint("https://api.deepseek.com", " deepseek-chat ")?.model, "deepseek-chat")
    }

    func testAddressesThatAreRefused() {
        XCTAssertEqual(problem("http://api.example.com/v1"), .notSecure, "plain http can be read on the way")
        XCTAssertEqual(problem("http://192.168.1.20:11434/v1"), .notSecure, "another machine is not this device")
        XCTAssertEqual(problem("http://localhost.example.com/v1"), .notSecure)
        XCTAssertEqual(problem("https://user:secret@api.example.com/v1"), .carriesCredentials)
        XCTAssertEqual(problem("api.example.com/v1"), .notAnAddress)
        XCTAssertEqual(problem("ftp://api.example.com"), .notAnAddress)
        XCTAssertEqual(problem("https://api.example.com/v1?key=abc"), .notAnAddress)
        XCTAssertEqual(problem(""), .notAnAddress)
        XCTAssertEqual(problem("https://api.example.com/v1", "  "), .noModel)
    }

    func testWhereRequestsGo() {
        func url(_ base: String) -> String { CompatibleWire.endpoint(base: URL(string: base)!).absoluteString }
        XCTAssertEqual(url("https://openrouter.ai/api/v1"), "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(url("https://api.deepseek.com"), "https://api.deepseek.com/v1/chat/completions",
                       "an address with no path gets the usual /v1")
        XCTAssertEqual(url("https://api.example.com/v1/chat/completions"), "https://api.example.com/v1/chat/completions")
        XCTAssertEqual(url("http://localhost:11434/v1"), "http://localhost:11434/v1/chat/completions")
    }

    func testASavedKeyNeverFollowsTheAddressToAnotherServer() {
        let first = endpoint("https://api.one.example/v1")!
        let sameServer = endpoint("https://api.one.example/other/v1", "another-model")!
        let other = endpoint("https://api.two.example/v1")!
        let otherPort = endpoint("https://api.one.example:8443/v1")!
        XCTAssertEqual(CompatibleEndpoint.keyToKeep(typed: "", saved: "saved-key", from: first, to: sameServer), "saved-key")
        XCTAssertNil(CompatibleEndpoint.keyToKeep(typed: "", saved: "saved-key", from: first, to: other))
        XCTAssertNil(CompatibleEndpoint.keyToKeep(typed: "", saved: "saved-key", from: first, to: otherPort))
        XCTAssertNil(CompatibleEndpoint.keyToKeep(typed: "", saved: "saved-key", from: nil, to: first))
        XCTAssertNil(CompatibleEndpoint.keyToKeep(typed: "", saved: nil, from: first, to: first))
        XCTAssertEqual(CompatibleEndpoint.keyToKeep(typed: "new-key", saved: "saved-key", from: first, to: other), "new-key")
        // The same server written another way is still the same server.
        XCTAssertEqual(endpoint("HTTPS://API.one.example:443/v1")?.origin, first.origin)
        XCTAssertNotEqual(endpoint("http://localhost:8080/v1")?.origin, endpoint("http://localhost/v1")?.origin)
    }

    func testTheEndpointIsKeptInPreferencesAndRemoved() throws {
        let suite = "AssistantCompatibleTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(CompatibleEndpoint.load(defaults))
        endpoint("https://openrouter.ai/api/v1", "vendor/model")!.save(defaults)
        XCTAssertEqual(CompatibleEndpoint.load(defaults), CompatibleEndpoint(address: "https://openrouter.ai/api/v1", model: "vendor/model"))
        defaults.set("http://elsewhere.example/v1", forKey: "assistant.compatible.address")
        XCTAssertNil(CompatibleEndpoint.load(defaults), "a stored address that would not be accepted is not used")
        CompatibleEndpoint.remove(defaults)
        XCTAssertNil(defaults.string(forKey: "assistant.compatible.model"))
    }

    // MARK: - Request

    func testRequest() {
        var messages: [[String: Any]] = []
        CompatibleWire.appendUserText("a cube", to: &messages)
        let body = CompatibleWire.requestBody(model: model, system: "SYS", tools: CompatibleWire.tools(fromMCP: mcpTools),
                                              messages: messages, options: AssistantRequestOptions())
        XCTAssertEqual(body["model"] as? String, "mistral-large-latest")
        XCTAssertEqual(body["stream"] as? Bool, true)
        let sent = body["messages"] as? [[String: Any]] ?? []
        XCTAssertEqual(sent.map { $0["role"] as? String }, ["system", "user"])
        XCTAssertEqual(sent.first?["content"] as? String, "SYS")
        XCTAssertEqual(sent.last?["content"] as? String, "a cube")
        let tool = (body["tools"] as? [[String: Any]])?.first
        XCTAssertEqual(tool?["type"] as? String, "function")
        XCTAssertEqual((tool?["function"] as? [String: Any])?["name"] as? String, "os3d")
        XCTAssertNotNil((tool?["function"] as? [String: Any])?["parameters"])
        XCTAssertEqual((body["stream_options"] as? [String: Any])?["include_usage"] as? Bool, true)
    }

    func testTheKeyHeaderIsLeftOutWhenThereIsNoKey() {
        XCTAssertEqual(CompatibleWire.headers(apiKey: "abc")["authorization"], "Bearer abc")
        XCTAssertNil(CompatibleWire.headers(apiKey: "")["authorization"], "a local server usually wants none")
    }

    // MARK: - Conversation

    func testToolAnswersAndPicturesGoBack() {
        let results: [(call: AssistantToolCall, content: [AssistantToolContent], isError: Bool)] = [
            (AssistantToolCall(id: "c1", name: "os3d", input: ["op": "state"], invalidInput: nil), [.text("{\"bodies\":[]}")], false),
            (AssistantToolCall(id: "c2", name: "os3d", input: ["op": "faces"], invalidInput: nil), [.text("no such body")], true),
            (AssistantToolCall(id: "c3", name: "os3d", input: ["op": "screenshot"], invalidInput: nil),
             [.image(mediaType: "image/png", base64: "AAAA")], false),
        ]
        var messages: [[String: Any]] = []
        AssistantProvider.compatible.appendToolResults(results, to: &messages)
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["tool", "tool", "tool", "user"])
        XCTAssertEqual(messages.prefix(3).map { $0["tool_call_id"] as? String }, ["c1", "c2", "c3"])
        XCTAssertEqual(messages[0]["content"] as? String, "{\"bodies\":[]}")
        XCTAssertEqual(messages[1]["content"] as? String, "Error: no such body", "a failure has to read as one")
        XCTAssertEqual(messages[2]["content"] as? String, "The picture follows in the next message.")
        let parts = messages[3]["content"] as? [[String: Any]] ?? []
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["text", "image_url"])
        XCTAssertEqual((parts.last?["image_url"] as? [String: Any])?["url"] as? String, "data:image/png;base64,AAAA")

        // A picture message is the app's, not the person's: a declined turn leaves it.
        CompatibleWire.removePendingUserText(from: &messages)
        XCTAssertEqual(messages.count, 4)
        CompatibleWire.appendUserText("next", to: &messages)
        CompatibleWire.removePendingUserText(from: &messages)
        XCTAssertEqual(messages.count, 4)
    }

    // MARK: - What a server may refuse

    func testTheTokenCountIsDroppedWhenAServerRefusesIt() {
        var options = AssistantRequestOptions()
        let refusal = Data(#"{"message":"Extra inputs are not permitted: stream_options"}"#.utf8)
        XCTAssertTrue(AssistantProvider.compatible.adjust(&options, afterStatus: 422, body: refusal))
        XCTAssertTrue(options.withoutUsage)
        let body = CompatibleWire.requestBody(model: model, system: "", tools: [], messages: [], options: options)
        XCTAssertNil(body["stream_options"])
        XCTAssertNil(body["tools"], "an empty tool list is left out too")
        XCTAssertFalse(AssistantProvider.compatible.adjust(&options, afterStatus: 422, body: refusal), "only once")
    }

    func testPicturesAreReplacedByWordsWhenAServerRefusesThem() {
        var picture: [[String: Any]] = []
        AssistantProvider.compatible.appendToolResults(
            [(AssistantToolCall(id: "c", name: "os3d", input: [:], invalidInput: nil), [.image(mediaType: "image/png", base64: "AAAA")], false)],
            to: &picture)
        var options = AssistantRequestOptions()
        let refusal = Data(#"{"error":{"message":"this model does not support image input"}}"#.utf8)
        XCTAssertFalse(AssistantProvider.compatible.adjust(&options, afterStatus: 400, body: refusal, conversation: []),
                       "nothing to drop when no picture was sent")
        XCTAssertFalse(AssistantProvider.compatible.adjust(&options, afterStatus: 401, body: refusal, conversation: picture),
                       "a refused key is not about pictures")
        XCTAssertTrue(AssistantProvider.compatible.adjust(&options, afterStatus: 400, body: refusal, conversation: picture))
        XCTAssertTrue(options.withoutPictures)
        let body = CompatibleWire.requestBody(model: model, system: "", tools: [], messages: picture, options: options)
        let text = json(body)
        XCTAssertFalse(text.contains("AAAA"), "the picture is not sent again")
        XCTAssertTrue(text.contains("does not accept pictures"))
        XCTAssertEqual((body["messages"] as? [[String: Any]])?.count, 3, "the conversation keeps its shape")
        XCTAssertFalse(AssistantProvider.compatible.adjust(&options, afterStatus: 400, body: refusal, conversation: picture))
    }

    // MARK: - Stream

    private func chunk(_ delta: [String: Any], finish: String? = nil) -> String {
        json(["choices": [["index": 0, "delta": delta, "finish_reason": finish as Any? ?? NSNull()] as [String: Any]]])
    }

    func testAStreamedReplyWithTextAndACallInPieces() {
        var stream = CompatibleStream()
        XCTAssertTrue(stream.endedMidReply)
        XCTAssertEqual(stream.consume(data: chunk(["role": "assistant", "content": ""])), .nothing)
        XCTAssertEqual(stream.consume(data: chunk(["reasoning_content": "hmm"])), .thinking)
        XCTAssertEqual(stream.consume(data: chunk(["content": "Building "])), .text("Building "))
        XCTAssertEqual(stream.consume(data: chunk(["content": "a block."])), .text("a block."))
        XCTAssertEqual(stream.consume(data: chunk(["tool_calls": [["index": 0, "id": "call_a", "type": "function",
                                                                    "function": ["name": "os3d", "arguments": ""]]]])),
                       .toolStarted(name: "os3d"))
        XCTAssertEqual(stream.consume(data: chunk(["tool_calls": [["index": 0, "function": ["arguments": "{\"op\":\"sk"]]]])), .nothing)
        XCTAssertEqual(stream.consume(data: chunk(["tool_calls": [["index": 0, "function": ["arguments": "etch.create\"}"]]]])), .nothing)
        XCTAssertEqual(stream.consume(data: chunk(["tool_calls": [["index": 1, "id": "call_b",
                                                                    "function": ["name": "os3d", "arguments": "{\"op\":\"state\"}"]]]])),
                       .toolStarted(name: "os3d"))
        XCTAssertEqual(stream.consume(data: chunk([:], finish: "tool_calls")), .nothing)
        XCTAssertFalse(stream.endedMidReply)
        _ = stream.consume(data: json(["choices": [], "usage": ["prompt_tokens": 120, "completion_tokens": 30]]))
        _ = stream.consume(data: "[DONE]")

        let reply = stream.reply
        XCTAssertEqual(reply.outcome, .toolCalls)
        XCTAssertEqual(reply.calls.map(\.id), ["call_a", "call_b"])
        XCTAssertEqual(reply.calls.map(\.op), ["sketch.create", "state"])
        XCTAssertEqual(reply.tokensIn, 120)
        XCTAssertEqual(reply.tokensOut, 30)
        XCTAssertEqual(reply.history.count, 1)
        XCTAssertEqual(reply.history[0]["role"] as? String, "assistant")
        XCTAssertEqual(reply.history[0]["content"] as? String, "Building a block.")
        let echoed = reply.history[0]["tool_calls"] as? [[String: Any]] ?? []
        XCTAssertEqual(echoed.map { $0["id"] as? String }, ["call_a", "call_b"])
        XCTAssertEqual((echoed[0]["function"] as? [String: Any])?["arguments"] as? String, "{\"op\":\"sketch.create\"}")
        XCTAssertFalse(json(reply.history).contains("hmm"), "what the model thought aloud is not sent back")
    }

    func testOutcomes() {
        var done = CompatibleStream()
        _ = done.consume(data: chunk(["content": "All done."], finish: "stop"))
        XCTAssertEqual(done.reply.outcome, .done)
        XCTAssertEqual(done.reply.history.count, 1)
        XCTAssertNil(done.reply.history[0]["tool_calls"])

        var cut = CompatibleStream()
        _ = cut.consume(data: chunk(["tool_calls": [["index": 0, "id": "c", "function": ["name": "os3d", "arguments": "{\"op\":\"fea"]]]]))
        _ = cut.consume(data: chunk([:], finish: "length"))
        let cutReply = cut.reply
        XCTAssertEqual(cutReply.outcome, .cutOff)
        XCTAssertEqual(cutReply.calls.first?.invalidInput, "{\"op\":\"fea", "half a call is refused, not run")
        let echoed = cutReply.history[0]["tool_calls"] as? [[String: Any]] ?? []
        XCTAssertEqual((echoed.first?["function"] as? [String: Any])?["arguments"] as? String, "{}",
                       "what goes back to the server is still JSON")
        XCTAssertTrue(cutReply.history[0]["content"] is NSNull)

        var declined = CompatibleStream()
        _ = declined.consume(data: chunk(["content": "I can"], finish: "content_filter"))
        XCTAssertEqual(declined.reply.outcome, .declined)
        XCTAssertTrue(declined.reply.history.isEmpty, "nothing of a declined reply is kept")

        // A local model that ends a tool call with "stop", and gives it no id.
        var local = CompatibleStream()
        _ = local.consume(data: chunk(["tool_calls": [["function": ["name": "os3d", "arguments": "{\"op\":\"state\"}"]]]], finish: "stop"))
        XCTAssertEqual(local.reply.outcome, .toolCalls)
        XCTAssertEqual(local.reply.calls.first?.id, "call_0")

        var empty = CompatibleStream()
        _ = empty.consume(data: chunk([:], finish: "stop"))
        XCTAssertTrue(empty.reply.history.isEmpty)

        var dropped = CompatibleStream()
        _ = dropped.consume(data: chunk(["content": "Half a"]))
        XCTAssertTrue(dropped.endedMidReply)
    }

    func testAFailureInTheStream() {
        var stream = CompatibleStream()
        XCTAssertEqual(stream.consume(data: #"{"error":{"message":"upstream model crashed","code":502}}"#),
                       .failed("upstream model crashed"))
        XCTAssertEqual(stream.failure, "upstream model crashed")
        XCTAssertEqual(stream.consume(data: "not json"), .nothing)

        var nulled = CompatibleStream()
        XCTAssertEqual(nulled.consume(data: #"{"choices":null,"error":{"message":"quota exceeded"}}"#), .failed("quota exceeded"))
    }

    func testTextThatSharesAChunkWithACallIsKept() {
        var stream = CompatibleStream()
        let both: [String: Any] = ["content": "Starting. ",
                                   "tool_calls": [["index": 0, "id": "c", "function": ["name": "os3d", "arguments": "{\"op\":\"state\"}"]]]]
        XCTAssertEqual(stream.consume(data: chunk(both)), .toolStarted(name: "os3d"))
        _ = stream.consume(data: chunk([:], finish: "tool_calls"))
        XCTAssertEqual(stream.reply.history.first?["content"] as? String, "Starting. ")
    }

    // MARK: - Errors

    func testErrorWordingNamesTheServer() {
        func message(_ status: Int, _ body: String) -> String {
            CompatibleWire.errorMessage(status: status, body: Data(body.utf8), host: "api.example.com")
        }
        XCTAssertTrue(message(401, #"{"error":{"message":"bad key"}}"#).contains("api.example.com did not accept this API key"))
        XCTAssertTrue(message(404, #"{"error":"model not found"}"#).contains("model not found"))
        XCTAssertTrue(message(404, "").contains("Check the server address and the model name"))
        XCTAssertTrue(message(503, #"{"detail":"overloaded"}"#).contains("overloaded"))
        XCTAssertEqual(message(400, #"{"message":"tools are not supported by this model"}"#), "tools are not supported by this model")
        XCTAssertTrue(message(418, "<html>").contains("418"))
        XCTAssertTrue(CompatibleWire.isWorthRetrying(status: 503))
        XCTAssertFalse(CompatibleWire.isWorthRetrying(status: 400))
    }
}
