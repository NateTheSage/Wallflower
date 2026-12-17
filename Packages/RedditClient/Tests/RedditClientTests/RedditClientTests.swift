import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import RedditClient

/// Answers requests from a queue of canned responses and records what was asked.
final class StubURLProtocol: URLProtocol {
    struct Stub {
        var status: Int
        var headers: [String: String] = [:]
        var body: Data = Data()
        /// The URL the response claims to come from, to imitate a followed redirect.
        var finalURL: URL? = nil
    }

    nonisolated(unsafe) static var stubs: [Stub] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    static let lock = NSLock()

    static func reset(_ stubs: [Stub]) {
        lock.lock(); defer { lock.unlock() }
        self.stubs = stubs
        requests = []
    }

    static var recordedRequests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return requests
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let stub = Self.stubs.isEmpty ? Stub(status: 500) : Self.stubs.removeFirst()
        Self.lock.unlock()

        let response = HTTPURLResponse(url: stub.finalURL ?? request.url!,
                                       statusCode: stub.status,
                                       httpVersion: "HTTP/1.1",
                                       headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Records requested sleeps and moves a fake clock forward instead of waiting.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000_000)
    private var recorded: [TimeInterval] = []

    var sleeps: [TimeInterval] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func sleep(_ seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(seconds)
        current = current.addingTimeInterval(seconds)
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        current = current.addingTimeInterval(seconds)
    }
}

final class RedditClientTests: XCTestCase {
    private var clock: FakeClock!

    override func setUp() {
        super.setUp()
        clock = FakeClock()
        StubURLProtocol.reset([])
    }

    private func makeClient(minimumRequestInterval: TimeInterval = 1, maxRetries: Int = 2) -> RedditClient {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [StubURLProtocol.self]
        let configuration = RedditClient.Configuration(acceptLanguage: "en-GB, en;q=0.9",
                                                       minimumRequestInterval: minimumRequestInterval,
                                                       maxRetries: maxRetries)
        let clock = self.clock!
        return RedditClient(configuration: configuration,
                            session: URLSession(configuration: sessionConfiguration),
                            sleep: { clock.sleep($0) },
                            now: { clock.now() })
    }

    private static let json = ["Content-Type": "application/json; charset=UTF-8"]
    private static let html = ["Content-Type": "text/html"]

    private func assertThrows(_ expected: RedditClientError,
                              _ body: () async throws -> Data,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await body()
            XCTFail("Expected \(expected), got data", file: file, line: line)
        } catch let error as RedditClientError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Expected \(expected), got \(error)", file: file, line: line)
        }
    }

    // MARK: - Requests

    func testBuildsJSONURLWithQueryAndBrowserHeaders() async throws {
        StubURLProtocol.reset([.init(status: 200, headers: Self.json, body: Data("{}".utf8))])
        let client = makeClient()

        _ = try await client.get(path: "/r/swift/hot/", query: ["limit": "2", "after": "t3_abc"])

        let request = try XCTUnwrap(StubURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://www.reddit.com/r/swift/hot.json?after=t3_abc&limit=2")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), RedditClient.Configuration.safariUserAgent)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept-Language"), "en-GB, en;q=0.9")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testNonJSONPathIsLeftAlone() {
        let client = makeClient()
        XCTAssertEqual(client.makeURL(path: "r/swift/.rss", query: [:], json: false).absoluteString,
                       "https://www.reddit.com/r/swift/.rss")
    }

    func testAcceptLanguageWeightsFollowingLanguages() {
        XCTAssertEqual(RedditClient.Configuration.preferredLanguages(["fr-FR", "fr", "en"]),
                       "fr-FR, fr;q=0.9, en;q=0.8")
        XCTAssertEqual(RedditClient.Configuration.preferredLanguages([]), "en-US, en;q=0.9")
    }

    // MARK: - Refusals

    func testNetworkSecurityPageIsBlocked() async {
        let page = Data("<html><body>You've been blocked by network security.</body></html>".utf8)
        StubURLProtocol.reset([.init(status: 403, headers: Self.html, body: page)])
        let client = makeClient()

        await assertThrows(.blocked) { try await client.get(path: "r/swift/hot") }
        XCTAssertEqual(StubURLProtocol.recordedRequests.count, 1, "a block is not retried")
    }

    func testPrivateSubredditIsForbiddenNotBlocked() async {
        let body = Data(#"{"reason": "private", "message": "Forbidden", "error": 403}"#.utf8)
        StubURLProtocol.reset([.init(status: 403, headers: Self.json, body: body)])
        let client = makeClient()

        await assertThrows(.forbidden(reason: "private")) { try await client.get(path: "r/secret") }
    }

    func testRedirectToLoginIsLoginRequired() async {
        let login = URL(string: "https://www.reddit.com/login/?dest=https%3A%2F%2Fwww.reddit.com%2Fr%2Fswift%2F.rss")!
        StubURLProtocol.reset([.init(status: 403, headers: Self.html, finalURL: login)])
        let client = makeClient()

        await assertThrows(.loginRequired) { try await client.get(path: "r/swift/.rss", json: false) }
    }

    func testNotFound() async {
        StubURLProtocol.reset([.init(status: 404, headers: Self.json, body: Data("{}".utf8))])
        let client = makeClient()

        await assertThrows(.notFound) { try await client.get(path: "r/doesnotexist") }
    }

    // MARK: - Back-off

    func testRateLimitedRequestWaitsRetryAfterThenSucceeds() async throws {
        StubURLProtocol.reset([
            .init(status: 429, headers: ["Retry-After": "7"]),
            .init(status: 200, headers: Self.json, body: Data("{}".utf8)),
        ])
        let client = makeClient()

        let data = try await client.get(path: "r/swift/hot")

        XCTAssertEqual(data, Data("{}".utf8))
        XCTAssertEqual(StubURLProtocol.recordedRequests.count, 2)
        XCTAssertEqual(clock.sleeps.first, 7, "waits as long as Reddit asked")
    }

    func testRateLimitGivesUpAfterMaxRetries() async {
        let limited = StubURLProtocol.Stub(status: 429, headers: ["Retry-After": "3"])
        StubURLProtocol.reset([limited, limited, limited])
        let client = makeClient(maxRetries: 2)

        await assertThrows(.rateLimited(retryAfter: 3)) { try await client.get(path: "r/swift/hot") }
        XCTAssertEqual(StubURLProtocol.recordedRequests.count, 3)
    }

    func testServerErrorIsRetriedWithBackoff() async throws {
        StubURLProtocol.reset([
            .init(status: 503),
            .init(status: 200, headers: Self.json, body: Data("{}".utf8)),
        ])
        let client = makeClient(minimumRequestInterval: 1)

        _ = try await client.get(path: "r/swift/hot")

        XCTAssertEqual(clock.sleeps.first, 2, "first back-off is twice the request interval")
    }

    // MARK: - Pacing

    func testRequestsAreSpacedOut() async throws {
        let ok = StubURLProtocol.Stub(status: 200, headers: Self.json, body: Data("{}".utf8))
        StubURLProtocol.reset([ok, ok, ok])
        let client = makeClient(minimumRequestInterval: 1.5)

        _ = try await client.get(path: "r/a")
        _ = try await client.get(path: "r/b")
        clock.advance(10)
        _ = try await client.get(path: "r/c")

        XCTAssertEqual(clock.sleeps, [1.5], "only the back-to-back request waits")
    }

    func testExhaustedRateLimitWaitsForReset() async throws {
        StubURLProtocol.reset([
            .init(status: 200,
                  headers: ["Content-Type": "application/json",
                            "x-ratelimit-remaining": "0",
                            "x-ratelimit-used": "100",
                            "x-ratelimit-reset": "12"],
                  body: Data("{}".utf8)),
            .init(status: 200, headers: Self.json, body: Data("{}".utf8)),
        ])
        let client = makeClient(minimumRequestInterval: 1)

        _ = try await client.get(path: "r/a")
        let status = await client.rateLimit
        XCTAssertEqual(status?.remaining, 0)
        XCTAssertEqual(status?.used, 100)
        _ = try await client.get(path: "r/b")

        XCTAssertEqual(clock.sleeps, [12], "waits until the limit resets")
    }
}
