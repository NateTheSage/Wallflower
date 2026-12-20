import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads public Reddit content the way a logged-out web visitor does: no account, no token,
/// browser-style headers, and a human reading pace.
///
/// All requests share one schedule: a short burst is allowed (as when a browser opens a page),
/// then requests are spaced out. Each request reserves its place in the schedule before it
/// waits, so requests made at the same moment from different screens are still spaced out.
/// A request whose task is cancelled (say, the screen that wanted it was closed) gives up its
/// place and is never sent.
public actor RedditClient {
    public static let shared = RedditClient()

    public nonisolated let configuration: Configuration
    /// The most recent rate-limit headers Reddit sent, if it sent any.
    public private(set) var rateLimit: RateLimitStatus?
    /// What happens to Reddit's cookies. Change it with `setCookiePolicy(_:)`.
    public private(set) var cookiePolicy: CookiePolicy

    private var session: URLSession
    private let sessionWasProvided: Bool
    /// Downloads media for saved posts, without cookies and with redirects checked.
    public nonisolated let media: MediaDownloader
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let now: @Sendable () -> Date

    // Request schedule: a token bucket that may go negative. Each request takes one token;
    // a negative balance is the queue of requests already waiting.
    private var tokens: Double
    private var lastRefill: Date?
    private var pausedUntil: Date?

    public init(configuration: Configuration = Configuration(),
                session: URLSession? = nil,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = RedditClient.taskSleep,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.configuration = configuration
        self.cookiePolicy = configuration.cookiePolicy
        self.session = session ?? URLSession(configuration: Self.makeSessionConfiguration(configuration.cookiePolicy))
        self.sessionWasProvided = session != nil
        self.media = MediaDownloader(baseConfiguration: session?.configuration,
                                     userAgent: configuration.userAgent,
                                     acceptLanguage: configuration.acceptLanguage)
        self.sleep = sleep
        self.now = now
        self.tokens = Double(max(1, configuration.burstSize))
    }

    /// Fetches `path` from Reddit. With `json` (the default) `.json` is appended, so `r/swift/hot`
    /// fetches `https://www.reddit.com/r/swift/hot.json`. Throws `CancellationError` if the
    /// calling task is cancelled.
    public func get(path: String, query: [String: String] = [:], json: Bool = true) async throws -> Data {
        guard Self.isSafePath(path) else {
            throw RedditClientError.forbidden(reason: "not a Reddit page address")
        }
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

    // MARK: - Media

    /// Downloads an image or other file hosted by Reddit itself (such as i.redd.it), for saving
    /// a post. Other hosts are refused, so saving never contacts a third-party site. Media
    /// doesn't count against the API pace, but a cancelled task still stops the download.
    public nonisolated func getMedia(_ url: URL, maxBytes: Int = 25_000_000) async throws -> Data {
        let file = try await media.download(url, kind: .redditMedia, maxBytes: maxBytes)
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }

    /// True for https addresses on the hosts Reddit serves images and media from: redd.it,
    /// redditmedia.com and redditstatic.com, with their subdomains. reddit.com itself is not
    /// included: its addresses are pages, not media. No user names or passwords.
    public static func isRedditMediaURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else {
            return false
        }
        let hosts = ["redd.it", "redditmedia.com", "redditstatic.com"]
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: - Cookies

    /// Changes what happens to Reddit's cookies from now on. Moving away from `.persistent`
    /// deletes the Reddit cookies already stored.
    public func setCookiePolicy(_ policy: CookiePolicy) {
        guard policy != cookiePolicy else { return }
        if cookiePolicy == .persistent {
            Self.deleteStoredRedditCookies()
        }
        cookiePolicy = policy
        policy.store()
        if !sessionWasProvided {
            session.finishTasksAndInvalidate()
            session = URLSession(configuration: Self.makeSessionConfiguration(policy))
        }
    }

    /// Forgets Reddit's cookies (stored and in memory) and cached responses, so the next
    /// request looks like a first visit. The cookie setting itself is unchanged.
    public func clearCookiesAndCache() {
        Self.deleteStoredRedditCookies()
        session.configuration.urlCache?.removeAllCachedResponses()
        URLCache.shared.removeAllCachedResponses()
        if !sessionWasProvided {
            // A new session starts with an empty in-memory cookie store.
            session.finishTasksAndInvalidate()
            session = URLSession(configuration: Self.makeSessionConfiguration(cookiePolicy))
        }
    }

    /// Deletes Reddit's cookies from the app's permanent cookie store.
    public static func deleteStoredRedditCookies(from storage: HTTPCookieStorage = .shared) {
        for cookie in storage.cookies ?? [] where Self.isRedditDomain(cookie.domain) {
            storage.deleteCookie(cookie)
        }
    }

    static func isRedditDomain(_ domain: String) -> Bool {
        let host = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == "reddit.com" || host.hasSuffix(".reddit.com")
    }

    // MARK: - Request building

    /// True for paths made only of plain segments (`r/swift/hot`, `r/a+b/new`, `by_id/t3_abc`):
    /// letters, digits and `_ - + . ~`, with no `.` or `..` segments. Subreddit names typed by
    /// the person or sent by Reddit end up in paths, so anything else is refused rather than
    /// sent somewhere unexpected.
    public static func isSafePath(_ path: String) -> Bool {
        let segments = path.split(separator: "/", omittingEmptySubsequences: true)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-+.~")
        return segments.allSatisfy { segment in
            segment != "." && segment != ".." && segment.unicodeScalars.allSatisfy(allowed.contains)
        }
    }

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

    static func makeSessionConfiguration(_ cookiePolicy: CookiePolicy) -> URLSessionConfiguration {
        let sessionConfiguration: URLSessionConfiguration
        switch cookiePolicy {
        case .persistent:
            sessionConfiguration = .default
            sessionConfiguration.httpCookieStorage = HTTPCookieStorage.shared
            sessionConfiguration.httpShouldSetCookies = true
            sessionConfiguration.httpCookieAcceptPolicy = .always
        case .session:
            // An ephemeral configuration keeps cookies in memory only: gone when the app quits.
            sessionConfiguration = .ephemeral
            sessionConfiguration.httpShouldSetCookies = true
            sessionConfiguration.httpCookieAcceptPolicy = .always
        case .none:
            sessionConfiguration = .ephemeral
            sessionConfiguration.httpCookieStorage = nil
            sessionConfiguration.httpShouldSetCookies = false
            sessionConfiguration.httpCookieAcceptPolicy = .never
        }
        sessionConfiguration.urlCache = URLCache.shared
        sessionConfiguration.requestCachePolicy = .useProtocolCachePolicy
        sessionConfiguration.timeoutIntervalForRequest = 30
        sessionConfiguration.timeoutIntervalForResource = 60
        sessionConfiguration.httpMaximumConnectionsPerHost = 2
        return sessionConfiguration
    }

    // MARK: - Schedule

    /// Waits for this request's place in the schedule. The place is reserved before waiting,
    /// so calls that arrive while others wait queue up behind them instead of joining them.
    private func waitForTurn() async throws {
        let wait = reserveTurn()
        do {
            if wait > 0 {
                try await sleep(wait)
            }
            try Task.checkCancellation()
        } catch {
            tokens += 1
            throw error
        }
    }

    private func reserveTurn() -> TimeInterval {
        let current = now()
        let rate = 1 / max(configuration.minimumRequestInterval, 0.001)
        if let last = lastRefill {
            tokens = min(Double(max(1, configuration.burstSize)), tokens + current.timeIntervalSince(last) * rate)
        }
        lastRefill = current
        var wait: TimeInterval = tokens >= 1 ? 0 : (1 - tokens) / rate
        tokens -= 1
        if let pausedUntil = pausedUntil {
            wait = max(wait, min(pausedUntil.timeIntervalSince(current), configuration.maximumWait))
        }
        return wait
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
        if status.remaining < 1, let resetsAt = status.resetsAt {
            pausedUntil = resetsAt
        } else {
            pausedUntil = nil
        }
    }

    // MARK: - Transport

    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let session = self.session
        let handle = CancellableTask()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error = error {
                        if (error as? URLError)?.code == .cancelled {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(throwing: RedditClientError.transport(error.localizedDescription))
                        }
                    } else if let response = response {
                        continuation.resume(returning: (data ?? Data(), response))
                    } else {
                        continuation.resume(throwing: RedditClientError.invalidResponse)
                    }
                }
                handle.start(task)
            }
        } onCancel: {
            handle.cancel()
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

/// Lets a cancellation that arrives before the data task exists still stop it.
private final class CancellableTask: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false

    func start(_ task: URLSessionDataTask) {
        lock.lock()
        self.task = task
        let cancelled = self.cancelled
        lock.unlock()
        if cancelled {
            task.cancel()
        } else {
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }
}

// MARK: - Cookie policy

/// What happens to the cookies Reddit gives logged-out visitors. Keeping them looks most like
/// an ordinary browser, but lets Reddit recognise the same visitor from one day to the next.
public enum CookiePolicy: String, CaseIterable, Codable, Sendable {
    /// Kept between launches, like a browser.
    case persistent
    /// Kept until the app quits.
    case session
    /// Never accepted or sent.
    case none

    /// The UserDefaults key the chosen policy is stored under. The app's settings screen can
    /// bind to it directly.
    public static let defaultsKey = "RedditClient.cookiePolicy"
    public static let defaultPolicy: CookiePolicy = .session

    /// The policy saved in UserDefaults, or `defaultPolicy` if none was chosen.
    public static func stored(in defaults: UserDefaults = .standard) -> CookiePolicy {
        defaults.string(forKey: defaultsKey).flatMap(CookiePolicy.init(rawValue:)) ?? defaultPolicy
    }

    public func store(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }

    public var title: String {
        switch self {
        case .persistent: return "Keep between launches"
        case .session: return "Keep until the app quits"
        case .none: return "Don't keep"
        }
    }
}

// MARK: - Configuration

extension RedditClient {
    public struct Configuration: Sendable {
        public var baseURL: URL
        /// The User-Agent sent with every request. Defaults to the Safari that ships with the
        /// installed macOS, which matches the networking stack these requests really go out through.
        public var userAgent: String
        public var acceptLanguage: String
        /// The steady pace once the burst is used up: the shortest gap between requests, in seconds.
        public var minimumRequestInterval: TimeInterval
        /// How many requests may go out back to back before the steady pace applies, as when a
        /// browser opens a page and loads several things at once.
        public var burstSize: Int
        /// How many times a rate-limited or failed (5xx) request is tried again.
        public var maxRetries: Int
        /// The longest the client waits in one go for a rate limit or back-off, in seconds.
        public var maximumWait: TimeInterval
        /// The cookie policy the client starts with.
        public var cookiePolicy: CookiePolicy

        public init(baseURL: URL = URL(string: "https://www.reddit.com")!,
                    userAgent: String = Configuration.currentSafariUserAgent,
                    acceptLanguage: String = Configuration.preferredLanguages(),
                    minimumRequestInterval: TimeInterval = 1.0,
                    burstSize: Int = 4,
                    maxRetries: Int = 2,
                    maximumWait: TimeInterval = 30,
                    cookiePolicy: CookiePolicy = CookiePolicy.stored()) {
            self.baseURL = baseURL
            self.userAgent = userAgent
            self.acceptLanguage = acceptLanguage
            self.minimumRequestInterval = minimumRequestInterval
            self.burstSize = burstSize
            self.maxRetries = maxRetries
            self.maximumWait = maximumWait
            self.cookiePolicy = cookiePolicy
        }

        public var headers: [String: String] {
            [
                "User-Agent": userAgent,
                "Accept": "application/json, text/plain, */*",
                "Accept-Language": acceptLanguage,
            ]
        }

        /// Safari's User-Agent for the system the app runs on.
        public static var currentSafariUserAgent: String {
            #if os(macOS)
            return safariUserAgent(macOSVersion: ProcessInfo.processInfo.operatingSystemVersion)
            #else
            return safariUserAgent(macOSVersion: OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))
            #endif
        }

        /// Safari's User-Agent on a given macOS. Safari always reports "Intel Mac OS X 10_15_7",
        /// even on Apple silicon; only its own version changes. Safari 14 to 18 came with
        /// macOS 11 to 15, and from macOS 26 the two share a version number.
        public static func safariUserAgent(macOSVersion version: OperatingSystemVersion) -> String {
            let major = version.majorVersion
            let safariMajor = major >= 26 ? major : major + 3
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
                + "Version/\(safariMajor).\(version.minorVersion) Safari/605.1.15"
        }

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

// MARK: - Links

/// Builds links to pages on reddit.com from paths in Reddit's data, such as permalinks. The
/// host is always www.reddit.com, whatever the path contains.
public enum RedditWebLink {
    public static func url(forPath path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.reddit.com"
        var decoded = path.removingPercentEncoding ?? path
        if let query = decoded.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            decoded = String(decoded[..<query])
        }
        components.path = decoded.hasPrefix("/") ? decoded : "/" + decoded
        return components.url
    }
}
