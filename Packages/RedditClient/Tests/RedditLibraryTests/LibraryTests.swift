import Foundation
import XCTest
@testable import RedditLibrary

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

final class SubredditNameTests: XCTestCase {
    func testNormalizesCommonForms() {
        for raw in ["swift", " r/swift ", "/r/swift/", "R/swift", "https://www.reddit.com/r/swift/hot/",
                    "old.reddit.com/r/swift", "reddit.com/r/swift/comments/abc/title/"] {
            XCTAssertEqual(SubredditName.normalize(raw), "swift", raw)
        }
        XCTAssertEqual(SubredditName.normalize("r/AskHistorians"), "AskHistorians", "case is kept")
        XCTAssertEqual(SubredditName.normalize("u_spez"), "u_spez")
    }

    func testRejectsInvalidNames() {
        for raw in ["", "r/", "a", "_underscore", "has space", "way_too_long_for_a_subreddit_name", "sw!ft"] {
            XCTAssertNil(SubredditName.normalize(raw), raw)
        }
    }

    func testParsesPastedListsAndCombinedLinks() {
        let text = """
        r/swift, iOSProgramming
        https://www.reddit.com/r/apple+mac+SWIFT/new
        %%%  /r/Rust/
        """
        XCTAssertEqual(SubredditName.parseList(text), ["swift", "iOSProgramming", "apple", "mac", "Rust"])
    }

    func testFullnames() {
        XCTAssertEqual(RedditFullname.post("abc"), "t3_abc")
        XCTAssertEqual(RedditFullname.post("t3_abc"), "t3_abc")
        XCTAssertEqual(RedditFullname.post("T3_abc"), "t3_abc")
        XCTAssertEqual(RedditFullname.comment("xyz"), "t1_xyz")
    }
}

final class LibraryTests: XCTestCase {
    // MARK: Subscriptions

    func testSubscribeCleansNamesIgnoresRepeatsAndSorts() {
        var library = Library()
        XCTAssertTrue(library.subscribe(to: "r/swift", at: t0))
        XCTAssertTrue(library.subscribe(to: "Apple", at: t0))
        XCTAssertFalse(library.subscribe(to: "SWIFT", at: t0), "names are case-insensitive")
        XCTAssertFalse(library.subscribe(to: "not valid", at: t0))
        XCTAssertTrue(library.subscribe(to: "rust", at: t0))

        XCTAssertEqual(library.subscriptions.map(\.name), ["Apple", "rust", "swift"])
        XCTAssertTrue(library.isSubscribed(to: "/r/Swift/"))

        XCTAssertTrue(library.unsubscribe(from: "r/SWIFT"))
        XCTAssertFalse(library.unsubscribe(from: "swift"))
        XCTAssertEqual(library.subscriptions.map(\.name), ["Apple", "rust"])
    }

    func testSetIcon() {
        var library = Library()
        library.subscribe(to: "swift", at: t0)
        library.setIcon(URL(string: "https://styles.redditmedia.com/icon.png"), for: "r/Swift")
        XCTAssertEqual(library.subscriptions.first?.iconURL?.absoluteString, "https://styles.redditmedia.com/icon.png")
    }

    // MARK: Groups

    func testGroups() {
        var library = Library()
        let id = library.createGroup(named: "  ", subreddits: ["swift", "r/Swift", "bad name", "rust"])
        XCTAssertEqual(library.groups.first?.name, "Untitled group")
        XCTAssertEqual(library.groups.first?.subreddits, ["swift", "rust"])

        library.renameGroup(id, to: "Programming")
        XCTAssertTrue(library.add("https://reddit.com/r/golang", toGroup: id))
        XCTAssertFalse(library.add("RUST", toGroup: id))
        library.remove("/r/Swift/", fromGroup: id)
        XCTAssertEqual(library.groups.first?.name, "Programming")
        XCTAssertEqual(library.groups.first?.subreddits, ["rust", "golang"])

        library.deleteGroup(id)
        XCTAssertTrue(library.groups.isEmpty)
    }

    // MARK: Saved

    func testSavedPostsAreNewestFirst() {
        var library = Library()
        library.save(SavedPost(id: "a", savedAt: at(10)))
        library.save(SavedPost(id: "b", savedAt: at(30)))
        library.save(SavedPost(id: "c", savedAt: at(20)))
        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_b", "t3_c", "t3_a"])
        XCTAssertTrue(library.isSaved(post: "c"))
        XCTAssertTrue(library.isSaved(post: "t3_c"))

        library.unsave(post: "t3_c")
        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_b", "t3_a"])
    }

    func testSavingAgainRefreshesDetailsButKeepsPlace() {
        var library = Library()
        library.save(SavedPost(id: "a", title: "Old title", author: "someone", savedAt: at(10)))
        library.save(SavedPost(id: "b", savedAt: at(20)))
        library.save(SavedPost(id: "a", subreddit: "swift", title: "New title", savedAt: at(99)))

        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_b", "t3_a"])
        let post = library.savedPosts[1]
        XCTAssertEqual(post.title, "New title")
        XCTAssertEqual(post.subreddit, "swift")
        XCTAssertEqual(post.author, "someone", "blanks keep the earlier value")
        XCTAssertEqual(post.savedAt, at(10))
    }

    func testSavedComments() {
        var library = Library()
        library.save(SavedComment(id: "x", body: "Nice", savedAt: at(1)))
        XCTAssertTrue(library.isSaved(comment: "t1_x"))
        library.unsave(comment: "x")
        XCTAssertTrue(library.savedComments.isEmpty)
    }

    // MARK: History

    func testRevisitMovesToTopWithNewTime() {
        var library = Library()
        library.recordVisit(HistoryEntry(id: "a", title: "A", visitedAt: at(10)))
        library.recordVisit(HistoryEntry(id: "b", visitedAt: at(20)))
        library.recordVisit(HistoryEntry(id: "a", visitedAt: at(30)))

        XCTAssertEqual(library.history.map(\.id), ["t3_a", "t3_b"])
        XCTAssertEqual(library.history[0].visitedAt, at(30))
        XCTAssertEqual(library.history[0].title, "A", "details from the earlier visit are kept")
        XCTAssertTrue(library.hasVisited(post: "b"))
    }

    func testPausedHistoryRecordsNothing() {
        var library = Library()
        library.historyEnabled = false
        library.recordVisit(HistoryEntry(id: "a", visitedAt: t0))
        XCTAssertTrue(library.history.isEmpty)
    }

    func testHistoryLimitDropsOldest() {
        var library = Library()
        library.historyLimit = 3
        for i in 0..<5 {
            library.recordVisit(HistoryEntry(id: "p\(i)", visitedAt: at(Double(i))))
        }
        XCTAssertEqual(library.history.map(\.id), ["t3_p4", "t3_p3", "t3_p2"])
        library.historyLimit = 1
        XCTAssertEqual(library.history.map(\.id), ["t3_p4"])
        library.removeFromHistory(post: "p4")
        XCTAssertTrue(library.history.isEmpty)
    }

    // MARK: Merging

    func testMergeAddsWithoutReplacing() {
        var mine = Library()
        mine.subscribe(to: "swift", at: at(1))
        mine.save(SavedPost(id: "a", title: "Mine", savedAt: at(5)))
        let groupID = mine.createGroup(named: "Code", subreddits: ["swift"])
        mine.recordVisit(HistoryEntry(id: "h", visitedAt: at(10)))

        var theirs = Library()
        theirs.subscribe(to: "SWIFT", iconURL: URL(string: "https://b.thumbs.redditmedia.com/s.png"), at: at(100))
        theirs.subscribe(to: "rust", at: at(100))
        theirs.save(SavedPost(id: "a", title: "Theirs", author: "op", savedAt: at(100)))
        theirs.save(SavedPost(id: "b", savedAt: at(3)))
        theirs.createGroup(named: "code", subreddits: ["swift", "golang"])
        theirs.createGroup(named: "News", subreddits: ["worldnews"])
        theirs.recordVisit(HistoryEntry(id: "h", visitedAt: at(50)))
        theirs.recordVisit(HistoryEntry(id: "i", visitedAt: at(20)))

        let summary = mine.merge(theirs)

        XCTAssertEqual(summary.subscriptions, 1)
        XCTAssertEqual(summary.groups, 1)
        XCTAssertEqual(summary.groupMembers, 1)
        XCTAssertEqual(summary.savedPosts, 1)
        XCTAssertEqual(summary.historyEntries, 1)

        XCTAssertEqual(mine.subscriptions.map(\.name), ["rust", "swift"])
        XCTAssertEqual(mine.subscriptions[1].addedAt, at(1), "existing subscription keeps its date")
        XCTAssertNotNil(mine.subscriptions[1].iconURL, "missing icon filled in")

        let saved = mine.savedPosts.first { $0.id == "t3_a" }
        XCTAssertEqual(saved?.title, "Mine", "existing details win on import")
        XCTAssertEqual(saved?.author, "op", "blanks filled in")
        XCTAssertEqual(saved?.savedAt, at(5))
        XCTAssertEqual(mine.savedPosts.map(\.id), ["t3_a", "t3_b"])

        XCTAssertEqual(mine.groups.first { $0.id == groupID }?.subreddits, ["swift", "golang"])
        XCTAssertEqual(mine.groups.count, 2)

        XCTAssertEqual(mine.history.map(\.id), ["t3_h", "t3_i"])
        XCTAssertEqual(mine.history[0].visitedAt, at(50), "the later visit wins")
    }

    func testMergeIntoItselfAddsNothing() {
        var library = Library()
        library.subscribe(to: "swift", at: t0)
        library.save(SavedPost(id: "a", savedAt: t0))
        library.createGroup(named: "G", subreddits: ["swift"])
        let copy = library
        XCTAssertTrue(library.merge(copy).isEmpty)
        XCTAssertEqual(library, copy)
    }
}

final class LibraryTransferTests: XCTestCase {
    private func sampleLibrary() -> Library {
        var library = Library()
        library.subscribe(to: "swift", iconURL: URL(string: "https://styles.redditmedia.com/i.png"), at: t0)
        library.createGroup(named: "Code", subreddits: ["swift", "rust"])
        library.save(SavedPost(id: "a", subreddit: "swift", title: "Hello", savedAt: t0))
        library.save(SavedComment(id: "c", body: "Hi", savedAt: t0))
        library.recordVisit(HistoryEntry(id: "h", title: "Seen", visitedAt: t0))
        library.historyLimit = 100
        return library
    }

    func testExportRoundTrips() throws {
        let library = sampleLibrary()
        let data = try LibraryTransfer.encode(library, savedAt: t0)
        XCTAssertEqual(try LibraryTransfer.decodeDocument(data), library)

        let (imported, format) = try LibraryTransfer.importLibrary(from: data, now: t0)
        XCTAssertEqual(format, .libraryExport)
        XCTAssertEqual(imported, library)

        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(#""format" : "wallflower-library""#))
        XCTAssertTrue(text.contains("2023-11-14T22:13:20Z"), "dates are readable ISO 8601")
    }

    func testExportsFromBeforeTheRenameStillOpen() throws {
        let data = Data(#"{"format":"redditos-library","version":1,"savedAt":"2026-01-01T00:00:00Z","library":{"subscriptions":[{"name":"swift","addedAt":"2026-01-01T00:00:00Z"}]}}"#.utf8)
        let (library, format) = try LibraryTransfer.importLibrary(from: data, now: t0)
        XCTAssertEqual(format, .libraryExport)
        XCTAssertEqual(library.subscriptions.map(\.name), ["swift"])
    }

    func testNewerVersionIsRefused() {
        let data = Data(#"{"format":"wallflower-library","version":99,"savedAt":"2026-01-01T00:00:00Z","library":{}}"#.utf8)
        XCTAssertThrowsError(try LibraryTransfer.importLibrary(from: data, now: t0)) { error in
            XCTAssertEqual(error as? LibraryTransfer.TransferError, .newerVersion(99))
        }
    }

    func testMissingFieldsStillOpen() throws {
        let data = Data(#"{"format":"wallflower-library","version":1,"savedAt":"2026-01-01T00:00:00Z","library":{"subscriptions":[{"name":"swift","addedAt":"2026-01-01T00:00:00Z"}]}}"#.utf8)
        let library = try LibraryTransfer.decodeDocument(data)
        XCTAssertEqual(library.subscriptions.map(\.name), ["swift"])
        XCTAssertTrue(library.historyEnabled)
        XCTAssertEqual(library.historyLimit, 5_000)
    }

    func testImportsOriginalRedditOSFavorites() throws {
        let data = Data(##"{"favorites":[{"name":"Games","subscriberCount":1,"activeUserCount":1,"iconImg":"https://a.thumbs.redditmedia.com/g.png","keyColor":"#545452"},{"name":"swift","subscriberCount":1,"activeUserCount":1,"iconImg":""}],"recentlyVisited":[]}"##.utf8)
        let (library, format) = try LibraryTransfer.importLibrary(from: data, now: t0)
        XCTAssertEqual(format, .legacyFavorites)
        XCTAssertEqual(library.subscriptions.map(\.name), ["Games", "swift"])
        XCTAssertEqual(library.subscriptions[0].iconURL?.absoluteString, "https://a.thumbs.redditmedia.com/g.png")
        XCTAssertNil(library.subscriptions[1].iconURL, "an empty icon is no icon")
    }

    func testImportsRedditSubscriptionsCSV() throws {
        let data = Data("subreddit\r\nswift\r\nAskHistorians\r\n\r\n".utf8)
        let (library, format) = try LibraryTransfer.importLibrary(from: data, now: t0)
        XCTAssertEqual(format, .redditSubscriptionsCSV)
        XCTAssertEqual(library.subscriptions.map(\.name), ["AskHistorians", "swift"])
    }

    func testImportsRedditSavedCSVTellingPostsFromComments() throws {
        let csv = """
        id,permalink
        abc,https://www.reddit.com/r/swift/comments/abc/some_title/
        def,/r/rust/comments/xyz/another_title/def/
        "ghi","https://old.reddit.com/r/apple/comments/ghi/quoted, title/"
        """
        let (library, format) = try LibraryTransfer.importLibrary(from: Data(csv.utf8), now: t0)
        XCTAssertEqual(format, .redditSavedCSV)
        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_abc", "t3_ghi"], "file order kept")
        XCTAssertEqual(library.savedPosts.map(\.subreddit), ["swift", "apple"])
        XCTAssertEqual(library.savedPosts[0].permalink, "/r/swift/comments/abc/some_title/")
        XCTAssertEqual(library.savedComments.map(\.id), ["t1_def"])
        XCTAssertEqual(library.savedComments.first?.subreddit, "rust")
    }

    func testImportsPastedList() throws {
        let (library, format) = try LibraryTransfer.importLibrary(from: Data("r/swift+rust\nApple".utf8), now: t0)
        XCTAssertEqual(format, .subredditList)
        XCTAssertEqual(library.subscriptions.map(\.name), ["Apple", "rust", "swift"])
    }

    func testNothingUsefulIsAnError() {
        XCTAssertThrowsError(try LibraryTransfer.importLibrary(from: Data("!!! ???".utf8), now: t0)) { error in
            XCTAssertEqual(error as? LibraryTransfer.TransferError, .nothingFound)
        }
    }

    func testCSVQuotes() {
        XCTAssertEqual(CSV.parse("a,\"b,\"\"c\"\"\",d\nx,,z"), [["a", "b,\"c\"", "d"], ["x", "", "z"]])
    }
}

final class LibraryStoreTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var fileURL: URL { folder.appendingPathComponent("Wallflower/library.json") }

    func testChangesAreSavedAndReopen() async throws {
        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        let added = try await store.update { $0.subscribe(to: "swift", at: t0) }
        XCTAssertTrue(added)
        try await store.update { $0.save(SavedPost(id: "a", savedAt: t0)) }

        let reopened = LibraryStore(fileURL: fileURL, now: { t0 })
        let library = await reopened.library
        XCTAssertEqual(library.subscriptions.map(\.name), ["swift"])
        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_a"])
        let note = await reopened.openNote
        XCTAssertNil(note)
    }

    func testUnchangedLibraryIsNotWritten() async throws {
        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        try await store.update { _ in }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testUnreadableFileIsMovedAsideNotOverwritten() async throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: fileURL)

        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        let note = await store.openNote
        guard case let .unreadableFileMovedAside(aside) = note else {
            return XCTFail("expected the file to be moved aside, got \(String(describing: note))")
        }
        XCTAssertEqual(try Data(contentsOf: aside), Data("not json".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let readOnly = await store.isReadOnly
        XCTAssertFalse(readOnly)
    }

    func testNewerFileOpensReadOnlyAndIsLeftAlone() async throws {
        let original = Data(#"{"format":"wallflower-library","version":2,"savedAt":"2026-01-01T00:00:00Z","library":{}}"#.utf8)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: fileURL)

        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        let note = await store.openNote
        XCTAssertEqual(note, .newerVersion(2))
        do {
            try await store.update { $0.subscribe(to: "swift", at: t0) }
            XCTFail("a read-only library must refuse changes")
        } catch {
            XCTAssertEqual(error as? LibraryStore.StoreError, .readOnly)
        }
        XCTAssertEqual(try Data(contentsOf: fileURL), original)
    }

    func testLegacyFavoritesComeInOnlyWhenThereIsNoLibrary() async throws {
        let legacyURL = folder.appendingPathComponent("redditOsData")
        try Data(#"{"favorites":[{"name":"swift","subscriberCount":0,"activeUserCount":0}],"recentlyVisited":[]}"#.utf8).write(to: legacyURL)

        let first = LibraryStore(fileURL: fileURL, legacyFavoritesURL: legacyURL, now: { t0 })
        let firstNote = await first.openNote
        XCTAssertEqual(firstNote, .importedLegacyFavorites(count: 1))
        let names = await first.library.subscriptions.map(\.name)
        XCTAssertEqual(names, ["swift"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "saved so it isn't imported again")

        try await first.update { _ = $0.unsubscribe(from: "swift") }
        let second = LibraryStore(fileURL: fileURL, legacyFavoritesURL: legacyURL, now: { t0 })
        let secondNote = await second.openNote
        XCTAssertNil(secondNote)
        let remaining = await second.library.subscriptions
        XCTAssertTrue(remaining.isEmpty, "a removed favorite doesn't come back")
    }

    func testChangesStream() async throws {
        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        var iterator = await store.changes().makeAsyncIterator()
        let initial = await iterator.next()
        XCTAssertEqual(initial?.subscriptions.count, 0)

        try await store.update { $0.subscribe(to: "swift", at: t0) }
        let changed = await iterator.next()
        XCTAssertEqual(changed?.subscriptions.map(\.name), ["swift"])
    }

    func testImportAndExportThroughTheStore() async throws {
        let store = LibraryStore(fileURL: fileURL, now: { t0 })
        let result = try await store.importData(Data("subreddit\nswift\nrust\n".utf8))
        XCTAssertEqual(result.format, .redditSubscriptionsCSV)
        XCTAssertEqual(result.summary.subscriptions, 2)

        let exported = try await store.exportData()
        let other = LibraryStore(fileURL: folder.appendingPathComponent("other.json"), now: { t0 })
        let second = try await other.importData(exported)
        XCTAssertEqual(second.format, .libraryExport)
        let names = await other.library.subscriptions.map(\.name)
        XCTAssertEqual(names, ["rust", "swift"])
    }
}

final class FeedPlanTests: XCTestCase {
    func testCombinesSubredditsIntoOnePath() {
        XCTAssertEqual(FeedPlan.paths(for: ["swift", "Apple", "r/rust", "SWIFT"], sort: .hot),
                       ["r/Apple+rust+swift/hot"])
        XCTAssertEqual(FeedPlan.paths(for: [], sort: .new), [])
    }

    func testSplitsLargeLists() {
        let names = (1...7).map { "sub\($0)" }
        XCTAssertEqual(FeedPlan.paths(for: names, sort: .new, maxPerRequest: 3),
                       ["r/sub1+sub2+sub3/new", "r/sub4+sub5+sub6/new", "r/sub7/new"])
        XCTAssertEqual(FeedPlan.paths(for: ["aaaa", "bbbb", "cccc"], sort: .top, maxPathLength: 9),
                       ["r/aaaa+bbbb/top", "r/cccc/top"])
    }

    private struct Item: Equatable {
        let id: String
        let created: TimeInterval
    }

    func testMergeNewestFirst() {
        let pages = [[Item(id: "a", created: 5), Item(id: "b", created: 1)],
                     [Item(id: "c", created: 3), Item(id: "a", created: 5)]]
        let merged = FeedPlan.merge(pages, sort: .new, id: \.id, created: { at($0.created) })
        XCTAssertEqual(merged.map(\.id), ["a", "c", "b"])
    }

    func testMergeTakesTurnsForRankedFeeds() {
        let pages = [[Item(id: "a1", created: 0), Item(id: "a2", created: 0), Item(id: "a3", created: 0)],
                     [Item(id: "b1", created: 0), Item(id: "a2", created: 0)]]
        let merged = FeedPlan.merge(pages, sort: .hot, id: \.id, created: { at($0.created) })
        XCTAssertEqual(merged.map(\.id), ["a1", "b1", "a2", "a3"])
    }
}

final class LibrarySafetyTests: XCTestCase {
    func testHostileImportFileIsCleanedUp() throws {
        let hostile = ##"""
        {"format":"wallflower-library","version":1,"savedAt":"2026-01-01T00:00:00Z","library":{
          "subscriptions":[
            {"name":"swift","addedAt":"2026-01-01T00:00:00Z","iconURL":"http://192.168.1.1/router.png"},
            {"name":"../../api","addedAt":"2026-01-01T00:00:00Z"},
            {"name":"rust","addedAt":"2026-01-01T00:00:00Z","iconURL":"https://tracker.example/pixel.gif"},
            {"name":"apple","addedAt":"2026-01-01T00:00:00Z","iconURL":"https://styles.redditmedia.com/a.png"}
          ],
          "groups":[{"id":"9E5B8B5C-6B6C-4A47-9F38-1D0A8E8F0C11","name":"","subreddits":["swift","bad name!"]}],
          "savedPosts":[
            {"id":"t3_abc","permalink":"@evil.example/phish","url":"javascript:alert(1)","thumbnail":"file:///etc/passwd","savedAt":"2026-01-01T00:00:00Z"},
            {"id":"t3_../../x","permalink":"/r/swift/comments/x/","savedAt":"2026-01-01T00:00:00Z"},
            {"id":"t3_def","permalink":"/r/swift/comments/def/title/","url":"https://example.org/article","thumbnail":"https://b.thumbs.redditmedia.com/t.jpg","savedAt":"2026-01-02T00:00:00Z"},
            {"id":"t3_def","title":"repeat","savedAt":"2026-01-03T00:00:00Z"}
          ],
          "savedComments":[{"id":"t1_ok1","permalink":"//evil.example/x","savedAt":"2026-01-01T00:00:00Z"}],
          "history":[{"id":"t3_zz9","permalink":"/r/swift/../../evil","visitedAt":"2026-01-01T00:00:00Z"}],
          "historyLimit": -5
        }}
        """##
        let (library, format) = try LibraryTransfer.importLibrary(from: Data(hostile.utf8), now: t0)
        XCTAssertEqual(format, .libraryExport)

        XCTAssertEqual(library.subscriptions.map(\.name), ["apple", "rust", "swift"], "invalid names dropped")
        XCTAssertEqual(library.subscriptions.compactMap(\.iconURL).map(\.host), ["styles.redditmedia.com"],
                       "only Reddit-hosted https icons kept")

        XCTAssertEqual(library.groups.first?.name, "Untitled group")
        XCTAssertEqual(library.groups.first?.subreddits, ["swift"])

        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_def", "t3_abc"], "bad ids and repeats dropped")
        let bad = try XCTUnwrap(library.savedPosts.first { $0.id == "t3_abc" })
        XCTAssertNil(bad.permalink)
        XCTAssertNil(bad.url, "only http and https links")
        XCTAssertNil(bad.thumbnail)
        XCTAssertNil(bad.redditURL)
        let good = try XCTUnwrap(library.savedPosts.first { $0.id == "t3_def" })
        XCTAssertEqual(good.url, "https://example.org/article", "ordinary link posts keep their link")
        XCTAssertEqual(good.redditURL?.absoluteString, "https://www.reddit.com/r/swift/comments/def/title/")
        XCTAssertEqual(good.thumbnail, "https://b.thumbs.redditmedia.com/t.jpg")

        XCTAssertNil(library.savedComments.first?.permalink)
        XCTAssertNil(library.history.first?.permalink, "paths with .. are refused")
        XCTAssertEqual(library.historyLimit, 0)
    }

    func testPermalinkRules() {
        XCTAssertEqual(Sanitize.permalink("/r/swift/comments/abc/a_title/"), "/r/swift/comments/abc/a_title/")
        XCTAssertEqual(Sanitize.permalink("r/swift/comments/abc/"), "/r/swift/comments/abc/")
        XCTAssertEqual(Sanitize.permalink("/user/someone/comments/abc/"), "/user/someone/comments/abc/")
        for hostile in ["@evil.example/phish", ".evil.example", "//evil.example/r/x", "/r/x/../../api",
                        "/r/x?next=https://evil.example", "/r/x%2F..%2F..", "/wiki/page", "/r/x\\evil"] {
            XCTAssertNil(Sanitize.permalink(hostile), hostile)
        }
    }

    func testImagesMustBeRedditHostedHTTPS() {
        XCTAssertNotNil(Sanitize.image("https://i.redd.it/abc.jpg"))
        XCTAssertNotNil(Sanitize.image("https://preview.redd.it/abc.jpg?width=640"))
        XCTAssertNotNil(Sanitize.image("https://styles.redditmedia.com/x.png"))
        for hostile in ["https://www.reddit.com/gallery/abc", "http://i.redd.it/abc.jpg", "https://i.redd.it.evil.example/a.png", "https://evilredd.it/a.png",
                        "https://user@i.redd.it/a.png", "https://192.168.1.1/a.png", "file:///etc/passwd", "self", "default"] {
            XCTAssertNil(Sanitize.image(hostile), hostile)
        }
    }

    func testAppCodeCanNotSaveInvalidItems() {
        var library = Library()
        library.save(SavedPost(id: "not an id", savedAt: t0))
        library.save(SavedComment(id: "", savedAt: t0))
        library.recordVisit(HistoryEntry(id: "x/../y", visitedAt: t0))
        XCTAssertTrue(library.savedPosts.isEmpty)
        XCTAssertTrue(library.savedComments.isEmpty)
        XCTAssertTrue(library.history.isEmpty)

        library.subscribe(to: "swift", at: t0)
        library.setIcon(URL(string: "https://tracker.example/pixel.gif"), for: "swift")
        XCTAssertNil(library.subscriptions.first?.iconURL)
    }

    func testRedditCSVWithBadRowsKeepsTheGoodOnes() throws {
        let csv = "id,permalink\nabc,/r/swift/comments/abc/t/\n<script>,/r/x/comments/y/\ndef,@evil.example/x\n"
        let (library, _) = try LibraryTransfer.importLibrary(from: Data(csv.utf8), now: t0)
        XCTAssertEqual(library.savedPosts.map(\.id), ["t3_abc", "t3_def"])
        XCTAssertNil(library.savedPosts[1].permalink)
    }

    func testStorageFileIsCompactAndExportIsReadable() throws {
        var library = Library()
        library.subscribe(to: "swift", at: t0)
        let compact = String(decoding: try LibraryTransfer.encode(library, savedAt: t0, readable: false), as: UTF8.self)
        let readable = String(decoding: try LibraryTransfer.encode(library, savedAt: t0), as: UTF8.self)
        XCTAssertFalse(compact.contains("\n"))
        XCTAssertTrue(readable.contains("\n"))
        XCTAssertEqual(try LibraryTransfer.decodeDocument(Data(compact.utf8)), library)
    }
}

