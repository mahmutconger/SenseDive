import Foundation
import Testing
@testable import SenseDiveCore

/// Plays the API without a network. Each test has its own address.
private final class FakeAPI: URLProtocol, @unchecked Sendable {
    struct Answer { var status = 200; var headers: [String: String] = [:]; var body = "" }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [URL: [Answer]] = [:]
    nonisolated(unsafe) private static var requests: [URL: [URLRequest]] = [:]

    static func client(_ list: [Answer]) -> (client: ClaudeClient, address: URL) {
        let address = URL(string: "https://\(UUID().uuidString).test/v1/messages")!
        lock.withLock { answers[address] = list }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeAPI.self]
        return (ClaudeClient(address: address, configuration: configuration), address)
    }
    static func requests(to address: URL) -> [URLRequest] { lock.withLock { requests[address] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let answer = Self.lock.withLock { () -> Answer? in
            Self.requests[url, default: []].append(request)
            return Self.answers[url]?.isEmpty == false ? Self.answers[url]!.removeFirst() : nil
        }
        guard let answer else { return client!.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)) }
        let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
}

private let question = ClaudeRequest(model: .haiku, turns: [.user("Merhaba")])
private let start = #"data: {"type":"message_start","message":{"content":[],"usage":{"input_tokens":25,"output_tokens":1}}}"#
private func text(_ text: String) -> String {
    #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"\#(text)"}}"#
}
private let ending = #"""
    data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":15}}

    event: message_stop
    data: {"type":"message_stop"}

    """#

private func collect(_ client: ClaudeClient) async -> ([ClaudeEvent], ClaudeFailure?) {
    var events: [ClaudeEvent] = []
    do {
        for try await event in client.events(for: question, key: "test") { events.append(event) }
        return (events, nil)
    } catch { return (events, error as? ClaudeFailure) }
}

@Test func requestHasWhatTheAPINeeds() throws {
    let date = try Date("2026-12-27T12:00:00Z", strategy: .iso8601)
    func body(_ model: ClaudeModel) throws -> [String: Any] {
        let request = ClaudeRequest(model: model, turns: [.user("Bir"), .assistant("İki"), .user("Üç")], today: date)
        return try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
    }
    let haiku = try body(.haiku), sonnet = try body(.sonnet)
    #expect(haiku["model"] as? String == "claude-haiku-5-5" && haiku["stream"] as? Bool == true)
    #expect(haiku["max_tokens"] as? Int == 4096)
    #expect((haiku["output_config"] as? [String: String]) == ["effort": "low"])
    #expect((haiku["messages"] as? [[String: String]])?.map { $0["role"] } == ["user", "assistant", "user"])
    #expect((haiku["system"] as? String)?.contains("Today is 2026-12-27.") == true)
    // The API refuses these for Haiku, or for every current model.
    for key in ["fallbacks", "temperature", "thinking"] { #expect(haiku[key] == nil) }
    #expect(sonnet["fallbacks"] as? String == "default")
}

@Test func readsAStreamedAnswer() async {
    let stream = [
        "event: message_start", start, "",
        #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"gizli"}}"#,
        #"data: {"type":"ping"}"#, #"data: {"type":"something_new","index":4}"#, "data: broken",
        text("Şu an\\u2028"), text(" on iki."), ending
    ].joined(separator: "\n")
    let (client, address) = FakeAPI.client([.init(body: stream)])
    let (events, failure) = await collect(client)
    #expect(failure == nil)
    #expect(events == [.usage(input: 25, output: 1), .text("Şu an\u{2028}"), .text(" on iki."), .usage(input: nil, output: 15), .stopped("end_turn")])
    let sent = FakeAPI.requests(to: address)
    #expect(sent.count == 1 && sent[0].httpMethod == "POST")
    #expect(sent[0].value(forHTTPHeaderField: "x-api-key") == "test")
    #expect(sent[0].value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
    #expect(sent[0].value(forHTTPHeaderField: "anthropic-beta") == nil)
}

/// Every model that ran is billed, also one that declined.
@Test func countsAllModelsThatRan() throws {
    let line = #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"input_tokens":10,"output_tokens":5,"iterations":[{"type":"message","input_tokens":12,"output_tokens":3},{"type":"fallback_message","input_tokens":10,"cache_read_input_tokens":2,"output_tokens":5}]}}"#
    var stream = ClaudeStream()
    #expect(try stream.events(in: Data(line.utf8)) == [.usage(input: 24, output: 8), .stopped("end_turn")])
}

@Test func reportsWhyThereIsNoAnswer() async {
    let cap = #"{"type":"error","error":{"type":"rate_limit_error","message":"x","details":{"error_code":"enforced_spend_limit_reached"}}}"#
    let cases: [(FakeAPI.Answer, ClaudeFailure)] = [
        (.init(status: 401), .badKey), (.init(status: 402), .billing), (.init(status: 403), .notAllowed),
        (.init(status: 413), .tooLarge), (.init(status: 400), .other(400)), (.init(status: 429, body: cap), .spendingCap),
        (.init(status: 429, headers: ["retry-after": "30"]), .tooMany), (.init(status: 500, headers: ["x-should-retry": "false"]), .busy),
        (.init(body: start + "\n" + text("Yarım")), .interrupted),
        (.init(body: start + "\n" + #"data: {"type":"error","error":{"type":"overloaded_error","message":"x"}}"# + "\n"), .busy)
    ]
    for (answer, expected) in cases {
        let (client, address) = FakeAPI.client([answer])
        #expect(await collect(client).1 == expected)
        #expect(FakeAPI.requests(to: address).count == 1, "\(expected)")
    }
    #expect(await collect(FakeAPI.client([]).client).1 == .offline)
}

@Test func triesAgainWhenTheAPIIsBusy() async {
    let now = ["retry-after": "0"]
    let (client, address) = FakeAPI.client([.init(status: 529, headers: now), .init(status: 429, headers: now), .init(body: text("Tamam.") + "\n" + ending)])
    let (events, failure) = await collect(client)
    #expect(failure == nil && events.first == .text("Tamam."))
    #expect(FakeAPI.requests(to: address).count == 3)
    let (stuck, other) = FakeAPI.client(Array(repeating: .init(status: 529, headers: now), count: 5))
    #expect(await collect(stuck).1 == .busy)
    #expect(FakeAPI.requests(to: other).count == 3)
}

@Test func costsFollowThePriceList() {
    #expect(abs(ClaudeModel.haiku.cost(ClaudeUsage(input: 1000, output: 200)) - 0.0002) < 1e-12)
    #expect(abs(ClaudeModel.haiku.cost(ClaudeUsage(input: 200_000, output: 0)) - 0.1) < 1e-12)
    #expect(abs(ClaudeModel.sonnet.cost(ClaudeUsage(input: 1000, output: 200)) - 0.004) < 1e-12)
}

@Test func spendingStartsAgainEachMonth() throws {
    let december = try Date("2026-12-27T12:00:00Z", strategy: .iso8601), january = try Date("2027-01-02T12:00:00Z", strategy: .iso8601)
    var spending = Spending()
    spending.add(1, at: december)
    spending.add(0.5, at: december)
    #expect(spending.total(at: december) == 1.5 && spending.total(at: january) == 0)
    spending.add(2, at: january)
    #expect(spending.total(at: january) == 2)
    #expect(try JSONDecoder().decode(Spending.self, from: JSONEncoder().encode(spending)) == spending)
}

/// Feeds the text letter by letter and returns each new part that may be read.
private func parts(_ text: String) -> [String] {
    var answer = GrowingAnswer(), ready = [""]
    for letter in text { if let next = answer.add(String(letter)) { ready.append(next) } }
    return zip(ready, ready.dropFirst()).map { String($1.dropFirst($0.count)) }
}

@Test func readsEachSentenceOnceItIsFinished() {
    #expect(parts("Sonuç 3.5 eder. Bu 19. yüzyılda da böyleydi. Bitti.") == ["Sonuç 3.5 eder. ", "Bu 19. yüzyılda da böyleydi. "])
    #expect(parts("  Merhaba") == [])
    // Not refused as a code, because its sentence follows.
    #expect(parts("1250\nBu bir çarpım. Evet.") == ["1250\nBu bir çarpım. "])
}

@Test func waitsForTheEndOfATable() {
    let table = "| Şehir | Nüfus |\n|---|---|\n| İzmir | 4 |\n"
    #expect(parts("İşte liste.\n\n" + table + "\nBu kadar. Son.") == ["İşte liste.\n", "\n", table + "\n", "Bu kadar. "])
}

@Test func growingAnswerIsReadPieceByPiece() throws {
    var session = Session(mode: .both)
    #expect(try session.submit("Bir.", from: .ask) == "Bir.")
    let id = session.newestID
    #expect(try session.grow(id, to: "Bir. İki.") == "İki.")
    #expect(try session.grow(id, to: "Bir. İki.") == nil)
    #expect(session.last?.original == "Bir. İki." && session.count == 1)
    // A secret is refused, and what was there stays.
    #expect(throws: ReplyIssue.sensitive) { try session.grow(id, to: "Bir. İki. Parola: mavi42kapı") }
    #expect(session.last?.original == "Bir. İki.")
    // Another answer is on screen, so this one only grows.
    _ = try session.submit("Başka.", from: .panel)
    #expect(try session.grow(id, to: "Bir. İki. Üç.") == nil)
    #expect(session.answers.first?.reply.original == "Bir. İki. Üç.")
    try session.hold("Bekleyen.", from: .ask)
    #expect(try session.grow(session.newestID, to: "Bekleyen. Uzadı.") == nil)
    #expect(session.waiting.first?.reply.original == "Bekleyen. Uzadı.")
    session.clear()
    #expect(try session.grow(id, to: "Bir. İki. Üç. Dört.") == nil && session.answers.isEmpty)
}
