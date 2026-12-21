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
    /// Content types by URL, for answers that shouldn't use the one guessed from the extension.
    nonisolated(unsafe) static var contentTypes: [String: String] = [:]
    /// Redirects by URL: answered with a 302 to the given address.
    nonisolated(unsafe) static var redirects: [String: String] = [:]
    static let lock = NSLock()

    static func reset(_ routes: [String: (Int, Data)], contentTypes: [String: String] = [:], redirects: [String: String] = [:]) {
        lock.lock(); defer { lock.unlock() }
        self.routes = routes.mapValues { (status: $0.0, body: $0.1) }
        self.contentTypes = contentTypes
        self.redirects = redirects
        requested = []
    }

    static func guessedType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "mp4": return "video/mp4"
        default: return "application/json"
        }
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
        let type = Self.contentTypes[key] ?? Self.guessedType(for: request.url!)
        let redirect = Self.redirects[key]
        Self.lock.unlock()
        if let redirect = redirect, let target = URL(string: redirect) {
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": redirect])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: route.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type])!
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

    // MARK: - Videos, external images and redirects

    private static func page(post: String) -> Data {
        Data(("[{\"kind\":\"Listing\",\"data\":{\"children\":[{\"kind\":\"t3\",\"data\":" + post
              + "}]}},{\"kind\":\"Listing\",\"data\":{\"children\":[]}}]").utf8)
    }

    func testSavesRedditVideoAndItsSound() async throws {
        let post = #"{"id":"vid","title":"A video","crosspost_parent_list":[{"secure_media":{"reddit_video":{"fallback_url":"https://v.redd.it/xyz/DASH_720.mp4?source=fallback","width":1280,"height":720}}}]}"#
        FakeReddit.reset([
            "https://www.reddit.com/comments/vid.json?limit=500&sort=top": (200, Self.page(post: post)),
            "https://v.redd.it/xyz/DASH_720.mp4?source=fallback": (200, Data("video".utf8)),
            "https://v.redd.it/xyz/DASH_AUDIO_128.mp4": (403, Data()),
            "https://v.redd.it/xyz/DASH_AUDIO_64.mp4": (200, Data("audio".utf8)),
        ])
        let (downloader, archive) = makeDownloader()
        _ = try await downloader.download(postID: "vid", savedAt: Date())

        let video = URL(string: "https://v.redd.it/xyz/DASH_720.mp4?source=fallback")!
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(archive.localFile(for: video, postID: "vid"))), Data("video".utf8))
        let audio = PostDownloader.audioCandidates(forVideo: video).compactMap { archive.localFile(for: $0, postID: "vid") }
        XCTAssertEqual(audio.count, 1)
        XCTAssertEqual(try Data(contentsOf: audio[0]), Data("audio".utf8))
        XCTAssertFalse(FakeReddit.requests.contains("https://v.redd.it/xyz/DASH_audio.mp4"), "stops at the first sound file found")
    }

    func testExternalImagesOnlyWhenAskedAndOnlyRealImages() async throws {
        let post = #"{"id":"ext","title":"Imgur","url":"https://i.imgur.com/cat.jpg"}"#
        let routes: [String: (Int, Data)] = [
            "https://www.reddit.com/comments/ext.json?limit=500&sort=top": (200, Self.page(post: post)),
            "https://i.imgur.com/cat.jpg": (200, Data("cat".utf8)),
        ]
        let image = URL(string: "https://i.imgur.com/cat.jpg")!

        FakeReddit.reset(routes)
        var (downloader, archive) = makeDownloader()
        _ = try await downloader.download(postID: "ext", savedAt: Date())
        XCTAssertFalse(FakeReddit.requests.contains(image.absoluteString), "off by default: other sites aren't contacted")
        XCTAssertNil(archive.localFile(for: image, postID: "ext"))

        FakeReddit.reset(routes)
        (downloader, archive) = makeDownloader()
        _ = try await downloader.download(postID: "ext", savedAt: Date(), includeExternalImages: true)
        XCTAssertNotNil(archive.localFile(for: image, postID: "ext"))

        FakeReddit.reset(routes, contentTypes: [image.absoluteString: "text/html"])
        (downloader, archive) = makeDownloader()
        _ = try await downloader.download(postID: "ext", savedAt: Date(), includeExternalImages: true)
        XCTAssertNil(archive.localFile(for: image, postID: "ext"), "a page pretending to be an image isn't saved")
    }

    func testRedirectsAwayFromRedditMediaAreNotFollowed() async throws {
        #if canImport(FoundationNetworking)
        throw XCTSkip("Linux Foundation can't send redirects from a URLProtocol; runs on macOS.")
        #else
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeReddit.self]
        FakeReddit.reset(["https://tracker.example/a.jpg": (200, Data("tracked".utf8))],
                         redirects: ["https://i.redd.it/a.jpg": "https://tracker.example/a.jpg"])
        let client = RedditClient(configuration: .init(cookiePolicy: .none), session: URLSession(configuration: configuration))
        do {
            _ = try await client.getMedia(URL(string: "https://i.redd.it/a.jpg")!)
            XCTFail("followed a redirect to another site")
        } catch {}
        XCTAssertFalse(FakeReddit.requests.contains("https://tracker.example/a.jpg"))
        #endif
    }

    func testExternalAddressesMustBePublicHTTPS() {
        let refused = ["http://i.imgur.com/a.jpg", "https://192.168.1.1/a.jpg", "https://[::1]/a.jpg",
                       "https://localhost/a.jpg", "https://printer.local/a.jpg", "https://router.lan/a.jpg",
                       "https://user:pw@i.imgur.com/a.jpg", "https://i.imgur.com:8443/a.jpg", "https://intranet/a.jpg",
                       "https://10.0.0.1/a.jpg", "file:///etc/passwd"]
        for raw in refused {
            XCTAssertFalse(MediaDownloader.isAllowed(URL(string: raw)!, kind: .externalImage), raw)
        }
        XCTAssertTrue(MediaDownloader.isAllowed(URL(string: "https://i.imgur.com/a.jpg")!, kind: .externalImage))
        XCTAssertFalse(MediaDownloader.isAllowed(URL(string: "https://i.imgur.com/a.jpg")!, kind: .redditMedia))
    }

    func testOversizedMediaIsRefusedAndNotLeftOnDisk() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeReddit.self]
        FakeReddit.reset(["https://i.redd.it/big.jpg": (200, Data(repeating: 7, count: 5_000))])
        let client = RedditClient(configuration: .init(cookiePolicy: .none), session: URLSession(configuration: configuration))
        let before = try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()).filter { $0.hasPrefix("wallflower-media-") }
        do {
            _ = try await client.getMedia(URL(string: "https://i.redd.it/big.jpg")!, maxBytes: 1_000)
            XCTFail("expected the size limit to apply")
        } catch {
            XCTAssertEqual(error as? RedditClientError, .httpStatus(413))
        }
        let after = try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()).filter { $0.hasPrefix("wallflower-media-") }
        XCTAssertEqual(Set(after), Set(before), "the partial file is deleted")
        let small = try await client.getMedia(URL(string: "https://i.redd.it/big.jpg")!, maxBytes: 10_000)
        XCTAssertEqual(small.count, 5_000)
    }

    func testAudioCandidatesSitNextToTheVideo() {
        let candidates = PostDownloader.audioCandidates(forVideo: URL(string: "https://v.redd.it/xyz/DASH_480.mp4?source=fallback")!)
        XCTAssertEqual(candidates.first?.absoluteString, "https://v.redd.it/xyz/DASH_AUDIO_128.mp4")
        XCTAssertTrue(candidates.allSatisfy { $0.host == "v.redd.it" && $0.query == nil })
    }
}
