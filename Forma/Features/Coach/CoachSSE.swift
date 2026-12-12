import Foundation

// MARK: - Server-sent events

/// One SSE frame: `id:` + `event:` + `data:` lines, ended by a blank line.
struct SSEFrame: Equatable, Sendable {
    var id: String?
    var event: String
    var data: String
}

/// A small, pure SSE parser (https://html.spec.whatwg.org/multipage/server-sent-events.html). Feed it lines without
/// their line terminator; it returns a frame when one completes. Besides the blank-line terminator it also closes a
/// frame when a new `id:`/`event:` line arrives after `data:`, so a transport that drops blank lines still works.
struct SSEFrameParser {
    private var id: String?
    private var event: String?
    private var data: [String] = []
    private var hasData = false
    /// The last `id:` seen (what a reconnect would send as Last-Event-ID).
    private(set) var lastEventId: String?

    init() {}

    mutating func feed(_ rawLine: String) -> SSEFrame? {
        var line = rawLine
        if line.hasSuffix("\r") { line.removeLast() }
        if line.isEmpty { return flush() }
        if line.hasPrefix(":") { return nil }                       // comment / keep-alive

        let field: String
        var value: String
        if let colon = line.firstIndex(of: ":") {
            field = String(line[..<colon])
            value = String(line[line.index(after: colon)...])
            if value.hasPrefix(" ") { value.removeFirst() }
        } else {
            field = line
            value = ""
        }

        var finished: SSEFrame?
        if (field == "id" || field == "event") && hasData { finished = flush() }
        switch field {
        case "id":
            if !value.contains("\0") { id = value; lastEventId = value }
        case "event":
            event = value
        case "data":
            data.append(value)
            hasData = true
        default:
            break                                                    // "retry" and unknown fields are ignored
        }
        return finished
    }

    /// End of stream: dispatch whatever is pending.
    mutating func finish() -> SSEFrame? { flush() }

    private mutating func flush() -> SSEFrame? {
        defer { id = nil; event = nil; data = []; hasData = false }
        guard hasData else { return nil }
        return SSEFrame(id: id, event: event ?? "message", data: data.joined(separator: "\n"))
    }
}

/// Splits a byte stream into lines, keeping empty lines (`AsyncLineSequence` drops them, and SSE needs them).
struct SSELineSplitter {
    private var buffer: [UInt8] = []

    mutating func push(_ byte: UInt8) -> String? {
        if byte == 0x0A {                                            // \n
            defer { buffer.removeAll(keepingCapacity: true) }
            return String(decoding: buffer, as: UTF8.self)
        }
        buffer.append(byte)
        return nil
    }

    mutating func rest() -> String? {
        guard !buffer.isEmpty else { return nil }
        defer { buffer.removeAll() }
        return String(decoding: buffer, as: UTF8.self)
    }
}

// MARK: - Coach stream events

struct CoachUsageTokens: Decodable, Sendable, Hashable {
    var inputTokens: Int?
    var outputTokens: Int?
    var cacheReadTokens: Int?
    var cacheWriteTokens: Int?
}

struct CoachMessageEnd: Decodable, Sendable, Hashable {
    var id: String?
    var state: String?
    var usage: CoachUsageTokens?
    var costUsd: Double?
}

struct CoachStreamError: Decodable, Sendable, Hashable {
    var code: String
    var message: String?
    var retryable: Bool?
}

enum CoachStreamEvent: Sendable, Equatable {
    case messageStart(id: String, userMessageId: String?)
    case textDelta(String)
    case textReplace(String)
    case status(label: String, tool: String?)
    case block(CoachBlock)
    case quickReplies([String])
    case messageEnd(CoachMessageEnd)
    case error(CoachStreamError)

    private struct Start: Decodable { var id: String; var userMessageId: String? }
    private struct Text: Decodable { var text: String }
    private struct Status: Decodable { var label: String; var tool: String? }
    private struct Replies: Decodable { var items: [String] }

    /// Typed event for a frame; nil for unknown events or bad JSON (ignored, never fatal).
    static func decode(_ frame: SSEFrame) -> CoachStreamEvent? {
        let data = Data(frame.data.utf8)
        let d = API.decoder
        switch frame.event {
        case "message_start": return (try? d.decode(Start.self, from: data)).map { .messageStart(id: $0.id, userMessageId: $0.userMessageId) }
        case "text_delta": return (try? d.decode(Text.self, from: data)).map { .textDelta($0.text) }
        case "text_replace": return (try? d.decode(Text.self, from: data)).map { .textReplace($0.text) }
        case "status": return (try? d.decode(Status.self, from: data)).map { .status(label: $0.label, tool: $0.tool) }
        case "block":
            guard let b = try? d.decode(CoachBlock.self, from: data) else { return nil }
            if case .unknown(let t) = b, t == "status" { return nil }
            return .block(b)
        case "quick_replies": return (try? d.decode(Replies.self, from: data)).map { .quickReplies($0.items) }
        case "message_end": return (try? d.decode(CoachMessageEnd.self, from: data)).map { .messageEnd($0) }
        case "error": return (try? d.decode(CoachStreamError.self, from: data)).map { .error($0) }
        default: return nil
        }
    }
}

/// Opens `POST /api/coach/chat/{threadId}/messages` and yields typed events as they arrive. Cancelling the consuming
/// task closes the connection (the caller then calls the cancel endpoint; the server keeps the partial text).
enum CoachChatStream {
    static func events(thread: String, body: CoachSendBody) -> AsyncThrowingStream<CoachStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = API.shared.request("POST", "/api/coach/chat/\(thread)/messages", body: body)
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.timeoutInterval = 300
                    let (bytes, res) = try await API.shared.session.bytes(for: req)
                    let status = (res as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
                        if status == 401 { NotificationCenter.default.post(name: .formaSignedOut, object: nil) }
                        throw API.error(status: status, data: data)
                    }
                    var splitter = SSELineSplitter()
                    var parser = SSEFrameParser()
                    for try await byte in bytes {
                        guard let line = splitter.push(byte) else { continue }
                        if let frame = parser.feed(line), let event = CoachStreamEvent.decode(frame) {
                            continuation.yield(event)
                        }
                    }
                    if let line = splitter.rest(), let frame = parser.feed(line), let event = CoachStreamEvent.decode(frame) {
                        continuation.yield(event)
                    }
                    if let frame = parser.finish(), let event = CoachStreamEvent.decode(frame) { continuation.yield(event) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
