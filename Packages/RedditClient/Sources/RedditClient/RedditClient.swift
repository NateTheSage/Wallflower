import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads public Reddit content the way a logged-out web visitor does: no account, no token,
/// browser-style headers, cookies kept between requests, and a human reading pace.
///
/// Every request goes through this actor one at a time, so pacing and back-off apply to the
/// whole app rather than to each screen separately.
public actor RedditClient {
    public static let shared = RedditClient()

    public nonisolated let configuration: Configuration
    /// The most recent rate-limit headers Reddit sent, if it sent any.
    public private(set) var rateLimit: RateLimitStatus?

    private let session: URLSession
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let now: @Sendable () -> Date
    private var lastRequestStart: Date?

    public init(configuration: Configuration = Configuration(),
                session: URLSession? = nil,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = RedditClient.taskSleep,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.configuration = configuration
        self.session = session ?? URLSession(configuration: Self.makeSessionConfiguration(configuration))
        self.sleep = sleep
        self.now = now
    }

    /// Fetches `path` from Reddit. With `json` (the default) `.json` is appended, so `r/swift/hot`
    /// fetches `https://www.reddit.com/r/swift/hot.json`.
    public func get(path: String, query: [String: String] = [:], json: Bool = true) async throws -> Data {
        let url = makeURL(path: path, query: query, json: json)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (field, value) in configuration.headers {
            request.setValue(value, forHTTPHeaderField: field)
        }

        var attempt = 0
        while true {
            try await waitForTurn()
            let (data, response) = try await send(request)
            recordRateLimit(from: response)
            do {
                return try Self.validate(data: data, response: response)
            } catch RedditClientError.rateLimited(let retryAfter) where attempt < configuration.maxRetries {
                attempt += 1
                try await sleep(backoff(attempt: attempt, retryAfter: retryAfter))
            } catch RedditClientError.httpStatus(let code) where code >= 500 && attempt < configuration.maxRetries {
                attempt += 1
                try await sleep(backoff(attempt: attempt, retryAfter: nil))
            }
        }
    }

    // MARK: - Request building

    nonisolated func makeURL(path: String, query: [String: String], json: Bool) -> URL {
        var trimmed = path
        while trimmed.hasPrefix("/") { trimmed.removeFirst() }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        var url = configuration.baseURL
        if !trimmed.isEmpty {
            url.appendPathComponent(trimmed)
        }
        if json {
            url.appendPathExtension("json")
        }
        guard !query.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url ?? url
    }

    static func makeSessionConfiguration(_ configuration: Configuration) -> URLSessionConfiguration {
        let sessionConfiguration = URLSessionConfiguration.default
        // Keep Reddit's logged-out visitor cookies between requests, like a browser.
        sessionConfiguration.httpCookieStorage = HTTPCookieStorage.shared
        sessionConfiguration.httpShouldSetCookies = true
        sessionConfiguration.httpCookieAcceptPolicy = .always
        sessionConfiguration.urlCache = URLCache.shared
        sessionConfiguration.requestCachePolicy = .useProtocolCachePolicy
        sessionConfiguration.timeoutIntervalForRequest = 30
        sessionConfiguration.timeoutIntervalForResource = 60
        sessionConfiguration.httpMaximumConnectionsPerHost = 2
        return sessionConfiguration
    }

    // MARK: - Pacing

    private func waitForTurn() async throws {
        var wait: TimeInterval = 0
        let current = now()
        if let last = lastRequestStart {
            wait = max(wait, configuration.minimumRequestInterval - current.timeIntervalSince(last))
        }
        if let rateLimit = rateLimit, rateLimit.remaining < 1, let resetAt = rateLimit.resetsAt {
            wait = max(wait, resetAt.timeIntervalSince(current))
        }
        if wait > 0 {
            try await sleep(min(wait, configuration.maximumWait))
        }
        lastRequestStart = now()
    }

    private func backoff(attempt: Int, retryAfter: TimeInterval?) -> TimeInterval {
        let exponential = configuration.minimumRequestInterval * pow(2, Double(attempt))
        return min(max(retryAfter ?? 0, exponential), configuration.maximumWait)
    }

    private func recordRateLimit(from response: URLResponse) {
        guard let http = response as? HTTPURLResponse,
              let status = RateLimitStatus(headers: http, receivedAt: now()) else {
            return
        }
        rateLimit = status
    }

    // MARK: - Transport

    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error = error {
                    continuation.resume(throwing: RedditClientError.transport(error.localizedDescription))
                } else if let response = response {
                    continuation.resume(returning: (data ?? Data(), response))
                } else {
                    continuation.resume(throwing: RedditClientError.invalidResponse)
                }
            }
            task.resume()
        }
    }

    // MARK: - Response classification

    static func validate(data: Data, response: URLResponse) throws -> Data {
        guard let http = response as? HTTPURLResponse else {
            throw RedditClientError.invalidResponse
        }
        if let path = http.url?.path, path.hasPrefix("/login") {
            throw RedditClientError.loginRequired
        }
        if (300...399).contains(http.statusCode),
           let location = http.value(forHTTPHeaderField: "Location"), location.contains("/login") {
            throw RedditClientError.loginRequired
        }
        switch http.statusCode {
        case 200...299:
            return data
        case 404:
            throw RedditClientError.notFound
        case 429:
            throw RedditClientError.rateLimited(retryAfter: retryAfter(from: http))
        case 403:
            if isBlockPage(data: data, response: http) {
                throw RedditClientError.blocked
            }
            throw RedditClientError.forbidden(reason: forbiddenReason(from: data))
        default:
            throw RedditClientError.httpStatus(http.statusCode)
        }
    }

    static func isBlockPage(data: Data, response: HTTPURLResponse) -> Bool {
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("json") {
            return false
        }
        // The block page is large HTML; look for its wording, and otherwise treat any HTML 403
        // to a JSON request as a block rather than as a private subreddit.
        let text = String(decoding: data, as: UTF8.self).lowercased()
        return text.contains("blocked by network security") || contentType.contains("html") || text.contains("<html")
    }

    static func forbiddenReason(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object["reason"] as? String
    }

    static func retryAfter(from response: HTTPURLResponse) -> TimeInterval? {
        if let value = response.value(forHTTPHeaderField: "Retry-After"), let seconds = TimeInterval(value), seconds > 0 {
            return seconds
        }
        if let value = response.value(forHTTPHeaderField: "x-ratelimit-reset"), let seconds = TimeInterval(value), seconds > 0 {
            return seconds
        }
        return nil
    }

    public static let taskSleep: @Sendable (TimeInterval) async throws -> Void = { seconds in
        guard seconds > 0 else { return }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

extension RedditClient {
    public struct Configuration: Sendable {
        public var baseURL: URL
        /// The User-Agent sent with every request. Defaults to Safari on macOS, which matches the
        /// networking stack these requests really go out through.
        public var userAgent: String
        public var acceptLanguage: String
        /// The shortest gap between two requests, in seconds: about the pace of someone reading.
        public var minimumRequestInterval: TimeInterval
        /// How many times a rate-limited or failed (5xx) request is tried again.
        public var maxRetries: Int
        /// The longest the client waits in one go before a request, in seconds.
        public var maximumWait: TimeInterval

        public init(baseURL: URL = URL(string: "https://www.reddit.com")!,
                    userAgent: String = Configuration.safariUserAgent,
                    acceptLanguage: String = Configuration.preferredLanguages(),
                    minimumRequestInterval: TimeInterval = 1.0,
                    maxRetries: Int = 2,
                    maximumWait: TimeInterval = 30) {
            self.baseURL = baseURL
            self.userAgent = userAgent
            self.acceptLanguage = acceptLanguage
            self.minimumRequestInterval = minimumRequestInterval
            self.maxRetries = maxRetries
            self.maximumWait = maximumWait
        }

        public var headers: [String: String] {
            [
                "User-Agent": userAgent,
                "Accept": "application/json, text/plain, */*",
                "Accept-Language": acceptLanguage,
            ]
        }

        public static let safariUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"

        /// The user's languages in Accept-Language form, for example `en-GB, en;q=0.9`.
        public static func preferredLanguages(_ languages: [String] = Locale.preferredLanguages) -> String {
            let picked = Array(languages.prefix(3))
            guard !picked.isEmpty else { return "en-US, en;q=0.9" }
            return picked.enumerated().map { index, language in
                index == 0 ? language : "\(language);q=\(String(format: "%.1f", 1.0 - Double(index) * 0.1))"
            }.joined(separator: ", ")
        }
    }
}

/// Reddit's `x-ratelimit-*` headers, when it sends them.
public struct RateLimitStatus: Equatable, Sendable {
    public let used: Double?
    public let remaining: Double
    public let resetsAt: Date?

    init?(headers: HTTPURLResponse, receivedAt: Date) {
        guard let remainingValue = headers.value(forHTTPHeaderField: "x-ratelimit-remaining"),
              let remaining = Double(remainingValue) else {
            return nil
        }
        self.remaining = remaining
        self.used = headers.value(forHTTPHeaderField: "x-ratelimit-used").flatMap(Double.init)
        self.resetsAt = headers.value(forHTTPHeaderField: "x-ratelimit-reset")
            .flatMap(Double.init)
            .map { receivedAt.addingTimeInterval($0) }
    }
}
