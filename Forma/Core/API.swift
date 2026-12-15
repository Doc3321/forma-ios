import Foundation

/// Where FORMA lives (chosen at sign-in, or baked in from the FORMA_HOST build secret) and demo mode for UI tests.
enum Config {
    static let demo = ProcessInfo.processInfo.arguments.contains("-demo")

    static var baseURL: URL {
        if let saved = UserDefaults.standard.string(forKey: "serverURL"), let u = URL(string: saved), u.host != nil { return u }
        if let s = Bundle.main.object(forInfoDictionaryKey: "FormaBaseURL") as? String, let u = URL(string: s), let h = u.host, !h.isEmpty, !h.contains("$") { return u }
        return URL(string: "https://forma.invalid")!
    }
    static var hasServer: Bool { demo || baseURL.host != "forma.invalid" }

    @discardableResult
    static func setServer(_ raw: String) -> Bool {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), u.scheme == "https", let h = u.host, h.contains(".") else { return false }
        UserDefaults.standard.set("https://" + h, forKey: "serverURL")
        return true
    }
}

/// FORMA API error: `{ "error": { "code", "message", "fields" } }`.
struct APIError: LocalizedError, Sendable {
    let status: Int
    let code: String
    let message: String
    var fields: [String: [String]] = [:]
    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

extension Notification.Name {
    static let formaSignedOut = Notification.Name("forma.signedOut")
}

/// JSON over HTTPS with the session cookie ("forma.session", kept by HTTPCookieStorage) and the CSRF header the
/// backend requires on every mutating request. Demo mode answers every request from `DemoFixtures`.
final class API: Sendable {
    static let shared = API()
    let session: URLSession

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = API.parseDate(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "bad date \(s)")
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    /// ISO 8601 with or without fractional seconds (any number of digits), or a plain yyyy-MM-dd date.
    static func parseDate(_ s: String) -> Date? {
        let f1 = ISO8601DateFormatter(); f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return d }
        let f2 = ISO8601DateFormatter(); f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: s) { return d }
        if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            let frac = s[s.index(after: dot)..<end].prefix(3)
            if let d = f1.date(from: String(s[..<dot]) + "." + frac + String(s[end...])) { return d }
        }
        if s.count == 10 { return DateOnly.parse(s) }
        if !s.hasSuffix("Z") && !s.contains("+") && s.count >= 19, let d = f2.date(from: String(s.prefix(19)) + "Z") { return d }
        return nil
    }

    private init() {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = .shared
        c.httpCookieAcceptPolicy = .always
        c.httpShouldSetCookies = true
        c.timeoutIntervalForRequest = 60
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        if Config.demo { c.protocolClasses = [DemoURLProtocol.self] }
        session = URLSession(configuration: c)
    }

    func url(_ path: String) -> URL { URL(string: path, relativeTo: Config.baseURL)!.absoluteURL }

    func request(_ method: String, _ path: String, body: (any Encodable)? = nil) -> URLRequest {
        var r = URLRequest(url: url(path))
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("1", forHTTPHeaderField: "X-Forma-Csrf")
        r.setValue("FormaiOS/1", forHTTPHeaderField: "X-Forma-Client")
        // Sign-in screens shouldn't spin for a minute when the server is unreachable.
        if path.hasPrefix("/api/auth/") { r.timeoutInterval = 15 }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? API.encoder.encode(AnyEncodable(body))
        }
        return r
    }

    private static let unreachable: Set<URLError.Code> = [
        .timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost,
        .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed,
    ]

    @discardableResult
    func send(_ req: URLRequest) async throws -> Data {
        let data: Data, res: URLResponse
        do { (data, res) = try await session.data(for: req) }
        catch let e as URLError where Self.unreachable.contains(e.code) {
            throw APIError(status: 0, code: "unreachable",
                           message: "Can't reach FORMA right now. Check your connection, or the server may be down. Try again in a few minutes.")
        }
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            NotificationCenter.default.post(name: .formaSignedOut, object: nil)
            throw APIError(status: 401, code: "unauthorized", message: "Please sign in again.")
        }
        guard (200..<300).contains(status) else { throw Self.error(status: status, data: data) }
        return data
    }

    static func error(status: Int, data: Data) -> APIError {
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let e = j?["error"] as? [String: Any]
        let fields = (e?["fields"] as? [String: [String]]) ?? [:]
        let message = (e?["message"] as? String) ?? (j?["message"] as? String) ?? (j?["title"] as? String) ?? "Something went wrong (\(status))."
        return APIError(status: status, code: (e?["code"] as? String) ?? (j?["error"] as? String) ?? "error", message: message, fields: fields)
    }

    // MARK: verbs

    func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T {
        try API.decoder.decode(T.self, from: try await send(request("GET", path)))
    }

    func post<T: Decodable>(_ path: String, _ body: (any Encodable)? = EmptyBody(), as: T.Type = T.self) async throws -> T {
        let data = try await send(request("POST", path, body: body))
        return try API.decoder.decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    func post(_ path: String, _ body: (any Encodable)? = EmptyBody()) async throws {
        try await send(request("POST", path, body: body))
    }

    func put<T: Decodable>(_ path: String, _ body: any Encodable, as: T.Type = T.self) async throws -> T {
        let data = try await send(request("PUT", path, body: body))
        return try API.decoder.decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    func put(_ path: String, _ body: any Encodable) async throws { try await send(request("PUT", path, body: body)) }

    func patch<T: Decodable>(_ path: String, _ body: any Encodable, as: T.Type = T.self) async throws -> T {
        let data = try await send(request("PATCH", path, body: body))
        return try API.decoder.decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    func patch(_ path: String, _ body: any Encodable) async throws { try await send(request("PATCH", path, body: body)) }

    func delete(_ path: String) async throws { try await send(request("DELETE", path)) }

    /// Multipart upload (progress photos, GPX/FIT files, imports).
    func upload<T: Decodable>(_ path: String, fileField: String = "file", fileName: String, mimeType: String, data fileData: Data,
                              fields: [String: String] = [:], as: T.Type = T.self) async throws -> T {
        let boundary = "forma-\(UUID().uuidString)"
        var r = request("POST", path)
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        for (k, v) in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(fileName)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        r.httpBody = body
        r.timeoutInterval = 180
        let data = try await send(r)
        return try API.decoder.decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }

    // MARK: session

    var hasSession: Bool {
        if Config.demo { return true }
        return (HTTPCookieStorage.shared.cookies(for: Config.baseURL) ?? []).contains { $0.name == "forma.session" && ($0.expiresDate ?? .distantFuture) > Date() }
    }

    func signOutLocally() {
        for c in HTTPCookieStorage.shared.cookies(for: Config.baseURL) ?? [] { HTTPCookieStorage.shared.deleteCookie(c) }
    }
}

struct EmptyBody: Encodable, Sendable {}
struct Ok: Decodable, Sendable {}

struct AnyEncodable: Encodable {
    let value: any Encodable
    init(_ value: any Encodable) { self.value = value }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

/// Untyped JSON for flexible payloads (free-form reports, metrics maps).
enum JSONValue: Codable, Sendable, Hashable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? { if case .object(let o) = self { return o[key] }; return nil }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var number: Double? { if case .number(let n) = self { return n }; return nil }
    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
}

/// The API's DateOnly ("yyyy-MM-dd") in the user's calendar.
enum DateOnly {
    static func string(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
    static func parse(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
    static var today: String { string(Date()) }
}

/// Demo mode (`-demo`, UI tests): every request is answered locally. Each feature registers its own fixtures in
/// `DemoFixtures.routes` (method + path prefix → JSON); unmatched GETs return `[]`, other methods `{}`.
final class DemoURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url?.path ?? "/"
        let method = request.httpMethod ?? "GET"
        let body = DemoFixtures.response(method: method, path: path)
        let res = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

enum DemoFixtures {
    /// "GET /api/foo" → JSON. Longest matching prefix wins. Features add entries in `DemoFixtures+<Feature>.swift`.
    static var routes: [String: String] {
        var all: [String: String] = core
        for table in [today, train, food, run, hoops, more, coach] { all.merge(table) { a, _ in a } }
        return all
    }

    static func response(method: String, path: String) -> String {
        let key = "\(method) \(path)"
        if let best = routes.keys.filter({ key.hasPrefix($0) }).max(by: { $0.count < $1.count }) { return routes[best]! }
        return method == "GET" ? "[]" : "{}"
    }

    static let core: [String: String] = [
        "GET /api/auth/me": #"{"id":"u1","email":"demo@example.com","displayName":"Alex","locale":"en","units":"Metric"}"#,
    ]
}
