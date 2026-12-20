import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
import RedditClient
@testable import RedditLibrary

/// A pretend Reddit: answers by full URL and records what was asked for.
final class FakeReddit: URLProtocol {
    nonisolated(unsafe) static var routes: [String: (status: Int, body: Data)] = [:]
    nonisolated(unsafe) static var requested: [String] = []
    static let lock = NSLock()

    static func reset(_ routes: [String: (Int, Data)]) {
        lock.lock(); defer { lock.unlock() }
        self.routes = routes.mapValues { (status: $0.0, body: $0.1) }
        requested = []
    }

    static var requests: [String] {
        lock.lock(); defer { lock.unlock() }
        return requested
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = request.url!.absoluteString
        Self.lock.lock()
        Self.requested.append(key)
        let route = Self.routes[key] ?? (status: 404, body: Data())
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: route.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: route.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class SavedPostArchiveTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testStoresReplacesAndDeletes() async throws {
        let archive = SavedPostArchive(folder: folder)
        let image = URL(string: "https://i.redd.it/abc.jpg")!
        try await archive.store(postID: "abc", document: Data("one".utf8), media: [image: Data("jpeg".utf8)])

        XCTAssertEqual(archive.document(for: "t3_abc"), Data("one".utf8))
        let local = try XCTUnwrap(archive.localFile(for: image, postID: "abc"))
        XCTAssertEqual(try Data(contentsOf: local), Data("jpeg".utf8))
        XCTAssertEqual(local.pathExtension, "jpg")
        XCTAssertNil(archive.localFile(for: URL(string: "https://i.redd.it/other.jpg")!, postID: "abc"))
        XCTAssertGreaterThan(archive.totalSize(), 0)

        try await archive.store(postID: "abc", document: Data("two".utf8), media: [:])
        XCTAssertEqual(archive.document(for: "abc"), Data("two".utf8))
        XCTAssertNil(archive.localFile(for: image, postID: "abc"), "a new copy replaces the old one whole")

        try await archive.delete(postID: "abc")
        XCTAssertFalse(archive.contains(postID: "abc"))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(leftovers, [], "no temporary folders left behind")
    }

    func testIDsCanNotLeaveTheArchiveFolder() async {
        let archive = SavedPostArchive(folder: folder)
        for hostile in ["../../etc", "t3_../x", "abc/def", ""] {
            XCTAssertNil(archive.postFolder(for: hostile), hostile)
            do {
                try await archive.store(postID: hostile, document: Data(), media: [:])
                XCTFail("stored under \(hostile)")
            } catch {
                XCTAssertEqual(error as? SavedPostArchive.ArchiveError, .invalidPostID)
            }
        }
    }

    func testMediaFileNamesAreStableAndSafe() {
        let a = SavedPostArchive.mediaFileName(for: URL(string: "https://i.redd.it/abc.png")!)
        XCTAssertEqual(a, SavedPostArchive.mediaFileName(for: URL(string: "https://i.redd.it/abc.png")!))
        XCTAssertTrue(a.hasSuffix(".png"))
        XCTAssertTrue(SavedPostArchive.mediaFileName(for: URL(string: "https://i.redd.it/x.weird-ext!")!).hasSuffix(".bin"))
    }
}

final class PostDownloaderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeDownloader() -> (PostDownloader, SavedPostArchive) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeReddit.self]
        let client = RedditClient(configuration: .init(minimumRequestInterval: 0.001, burstSize: 100, cookiePolicy: .none),
                                  session: URLSession(configuration: configuration))
        let archive = SavedPostArchive(folder: folder)
        return (PostDownloader(client: client, archive: archive), archive)
    }

    private static let page = Data(##"""
    [
      {"kind": "Listing", "data": {"children": [{"kind": "t3", "data": {
        "id": "abc", "title": "A gallery", "author": "op", "subreddit": "pics",
        "permalink": "/r/pics/comments/abc/a_gallery/", "url": "https://www.reddit.com/gallery/abc",
        "thumbnail": "https://b.thumbs.redditmedia.com/thumb.jpg", "created_utc": 1700000000.0,
        "preview": {"images": [{"source": {"url": "https://preview.redd.it/p.jpg?width=640&amp;s=sig"}}]},
        "gallery_data": {"items": [{"media_id": "second"}, {"media_id": "first"}]},
        "media_metadata": {
          "first": {"s": {"u": "https://preview.redd.it/first.jpg?a=1&amp;b=2"}},
          "second": {"s": {"u": "https://preview.redd.it/second.jpg"}},
          "elsewhere": {"s": {"u": "https://tracker.example/pixel.gif"}}
        }
      }}]}},
      {"kind": "Listing", "data": {"children": [{"kind": "t1", "data": {"id": "c1", "body": "Nice"}}]}}
    ]
    """##.utf8)

    func testDownloadsPostCommentsAndRedditImages() async throws {
        FakeReddit.reset([
            "https://www.reddit.com/comments/abc.json?limit=500&sort=top": (200, Self.page),
            "https://preview.redd.it/p.jpg?width=640&s=sig": (200, Data("preview".utf8)),
            "https://preview.redd.it/second.jpg": (200, Data("second".utf8)),
            "https://preview.redd.it/first.jpg?a=1&b=2": (200, Data("first".utf8)),
            "https://b.thumbs.redditmedia.com/thumb.jpg": (500, Data()),
        ])
        let (downloader, archive) = makeDownloader()
        let saved = try await downloader.download(postID: "abc", savedAt: Date(timeIntervalSince1970: 5))

        XCTAssertEqual(saved.id, "t3_abc")
        XCTAssertEqual(saved.title, "A gallery")
        XCTAssertEqual(saved.subreddit, "pics")
        XCTAssertEqual(saved.permalink, "/r/pics/comments/abc/a_gallery/")
        XCTAssertEqual(saved.createdAt, Date(timeIntervalSince1970: 1_700_000_000))

        XCTAssertEqual(archive.document(for: "abc"), Self.page, "the page is kept as Reddit sent it")
        XCTAssertNotNil(archive.localFile(for: URL(string: "https://preview.redd.it/second.jpg")!, postID: "abc"))
        XCTAssertNotNil(archive.localFile(for: URL(string: "https://preview.redd.it/first.jpg?a=1&b=2")!, postID: "abc"))
        XCTAssertNil(archive.localFile(for: URL(string: "https://b.thumbs.redditmedia.com/thumb.jpg")!, postID: "abc"),
                     "a failed image is skipped, not fatal")

        let requests = FakeReddit.requests
        XCTAssertFalse(requests.contains { $0.contains("tracker.example") }, "no third-party hosts")
        XCTAssertFalse(requests.contains { $0.contains("/gallery/") }, "the gallery page itself isn't fetched")
        XCTAssertEqual(Array(requests.dropFirst().prefix(3)), [
            "https://preview.redd.it/p.jpg?width=640&s=sig",
            "https://preview.redd.it/second.jpg",
            "https://preview.redd.it/first.jpg?a=1&b=2",
        ], "gallery images in the gallery's order")
    }

    func testNothingIsStoredWhenThePostCanNotBeFetched() async throws {
        FakeReddit.reset(["https://www.reddit.com/comments/abc.json?limit=500&sort=top": (403, Data(#"{"reason":"private"}"#.utf8))])
        let (downloader, archive) = makeDownloader()
        do {
            _ = try await downloader.download(postID: "abc", savedAt: Date())
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? RedditClientError, .forbidden(reason: "private"))
        }
        XCTAssertFalse(archive.contains(postID: "abc"))
    }

    func testWrongPostInTheAnswerIsRefused() async {
        let other = Data(#"[{"kind":"Listing","data":{"children":[{"kind":"t3","data":{"id":"zzz"}}]}},{}]"#.utf8)
        FakeReddit.reset(["https://www.reddit.com/comments/abc.json?limit=500&sort=top": (200, other)])
        let (downloader, archive) = makeDownloader()
        do {
            _ = try await downloader.download(postID: "t3_abc", savedAt: Date())
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PostDownloader.DownloadError, .unexpectedResponse)
        }
        XCTAssertFalse(archive.contains(postID: "abc"))
    }

    func testBadIDsAndSortsNeverReachTheNetwork() async {
        FakeReddit.reset([:])
        let (downloader, _) = makeDownloader()
        do {
            _ = try await downloader.download(postID: "../api/v1/me", savedAt: Date())
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PostDownloader.DownloadError, .invalidPostID)
        }
        XCTAssertEqual(FakeReddit.requests, [])
    }

    func testMediaIsOnlyFetchedFromReddit() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeReddit.self]
        FakeReddit.reset([:])
        let client = RedditClient(configuration: .init(cookiePolicy: .none), session: URLSession(configuration: configuration))
        for url in ["https://tracker.example/a.gif", "http://i.redd.it/a.jpg", "https://i.redd.it.evil.example/a.jpg"] {
            do {
                _ = try await client.getMedia(URL(string: url)!)
                XCTFail("fetched \(url)")
            } catch {
                XCTAssertEqual(error as? RedditClientError, .forbidden(reason: "not a Reddit media address"))
            }
        }
        XCTAssertEqual(FakeReddit.requests, [])
    }
}
