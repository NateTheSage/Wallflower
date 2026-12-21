import Foundation
import Combine
import RedditClient
import RedditLibrary

/// The person's own library (subscriptions, saved posts, saved comments and history) for the
/// app's screens. Everything stays on this Mac; nothing is sent to a Reddit account.
///
/// Changes are published on the main thread; call its methods from the main thread too.
/// Saving a post downloads it, with its comments and Reddit-hosted images, so it can be read
/// offline.
public final class LocalLibrary: ObservableObject {
    public static let shared = LocalLibrary()
    /// UserDefaults key, off by default: saving a post also downloads an image it links to on
    /// another site.
    public static let saveExternalMediaKey = "saveExternalMedia"

    @Published public private(set) var library = Library()
    /// Posts being downloaded for saving, by fullname (`t3_<id>`).
    @Published public private(set) var downloading: Set<String> = []
    /// The last thing that went wrong, worded for the person. Cleared by `dismissError()`.
    @Published public private(set) var lastError: String?
    /// Anything to tell the person about opening the library (see `LibraryStore.OpenNote`).
    @Published public private(set) var openNote: LibraryStore.OpenNote?
    /// Something that worked and is worth saying, such as what an import added.
    @Published public private(set) var notice: String?
    /// True while imported saved posts are being downloaded.
    @Published public private(set) var isDownloadingMissing = false

    public let store: LibraryStore
    public let archive: SavedPostArchive
    private let downloader: PostDownloader
    private var archivedPostCache: [String: SubredditPost] = [:]
    private var observation: Task<Void, Never>?

    public init(store: LibraryStore? = nil, archive: SavedPostArchive? = nil, client: RedditClient = .shared) {
        let fileURL = (try? LibraryStore.defaultFileURL())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("Wallflower/library.json")
        self.store = store ?? LibraryStore(fileURL: fileURL, legacyFavoritesURL: LibraryStore.legacyFavoritesURL())
        self.archive = archive ?? SavedPostArchive(folder: (try? SavedPostArchive.defaultFolder())
            ?? fileURL.deletingLastPathComponent().appendingPathComponent("Saved Posts", isDirectory: true))
        self.downloader = PostDownloader(client: client, archive: self.archive)

        let observedStore = self.store
        observation = Task { [weak self] in
            let note = await observedStore.openNote
            await MainActor.run { self?.openNote = note }
            for await library in await observedStore.changes() {
                await MainActor.run { self?.library = library }
            }
        }
    }

    deinit {
        observation?.cancel()
    }

    public func dismissError() {
        lastError = nil
    }

    /// Shows `message` the way library errors are shown.
    public func report(_ message: String) {
        lastError = message
    }

    public func dismissNotice() {
        notice = nil
    }

    public func dismissOpenNote() {
        openNote = nil
    }

    /// `openNote` worded for the person.
    public var openNoteMessage: String? {
        switch openNote {
        case nil:
            return nil
        case let .unreadableFileMovedAside(movedTo):
            return "Your library file couldn't be read, so a new one was started. The old file was kept as “\(movedTo.lastPathComponent)” in the same folder."
        case let .unreadableFileKept(at):
            return "Your library file at “\(at.path)” couldn't be read or moved aside, so changes can't be saved this session."
        case .newerVersion:
            return "Your library was saved by a newer version of the app. It's open read-only, so changes won't be saved."
        case let .importedLegacyFavorites(count):
            return count == 1
                ? "Your favorite subreddit from the earlier version is now a subscription."
                : "Your \(count) favorite subreddits from the earlier version are now subscriptions."
        }
    }

    // MARK: - Subscriptions

    public var subscriptions: [LibrarySubreddit] { library.subscriptions }

    public func isSubscribed(to name: String) -> Bool {
        library.isSubscribed(to: name)
    }

    public func toggleSubscription(to name: String, iconURL: String? = nil) {
        let subscribed = isSubscribed(to: name)
        let icon = iconURL.flatMap(URL.init(string:))
        update { library in
            if subscribed {
                library.unsubscribe(from: name)
            } else {
                library.subscribe(to: name, iconURL: icon, at: Date())
            }
        }
    }

    // MARK: - Groups

    public var groups: [SubredditGroup] { library.groups }

    public func createGroup(named name: String, subreddits: [String] = []) {
        update { $0.createGroup(named: name, subreddits: subreddits) }
    }

    public func renameGroup(_ id: UUID, to name: String) {
        update { $0.renameGroup(id, to: name) }
    }

    public func deleteGroup(_ id: UUID) {
        update { $0.deleteGroup(id) }
    }

    public func add(_ subreddit: String, toGroup id: UUID) {
        update { $0.add(subreddit, toGroup: id) }
    }

    public func remove(_ subreddit: String, fromGroup id: UUID) {
        update { $0.remove(subreddit, fromGroup: id) }
    }

    // MARK: - Saved posts

    public func isSaved(_ post: SubredditPost) -> Bool {
        library.isSaved(post: post.id)
    }

    public func isDownloading(_ post: SubredditPost) -> Bool {
        downloading.contains(RedditFullname.post(post.id))
    }

    /// Saves `post` for reading offline (downloading it first), or removes a saved post and
    /// its offline copy.
    public func toggleSave(_ post: SubredditPost, commentSort: String = "top") {
        let fullname = RedditFullname.post(post.id)
        if isSaved(post) {
            archivedPostCache[fullname] = nil
            let archive = self.archive
            update { $0.unsave(post: fullname) }
            Task { try? await archive.delete(postID: fullname) }
            return
        }
        guard !downloading.contains(fullname) else { return }
        downloading.insert(fullname)

        let downloader = self.downloader
        let store = self.store
        let title = post.title
        let external = UserDefaults.standard.bool(forKey: Self.saveExternalMediaKey)
        Task { [weak self] in
            var failure: String?
            do {
                let saved = try await downloader.download(postID: fullname, commentSort: commentSort, savedAt: Date(),
                                                          includeExternalImages: external)
                try await store.update { $0.save(saved) }
            } catch {
                failure = "Couldn't save “\(title)”. \(Self.describe(error))"
            }
            await MainActor.run {
                self?.downloading.remove(fullname)
                if let failure = failure {
                    self?.lastError = failure
                }
            }
        }
    }

    /// Saved posts, newest first, read from their offline copies.
    public var savedPosts: [SubredditPost] {
        library.savedPosts.compactMap { archivedPost($0.id) }
    }

    /// Saved posts without an offline copy yet, usually brought in from Reddit's data export.
    public var savedPostsWithoutCopy: [SavedPost] {
        library.savedPosts.filter { !archive.contains(postID: $0.id) }
    }

    /// Downloads the saved posts that have no offline copy, one at a time. Posts Reddit no
    /// longer has (deleted, or in a private subreddit) are kept in the list and counted.
    public func downloadMissingSavedPosts() {
        guard !isDownloadingMissing else { return }
        let missing = savedPostsWithoutCopy
        guard !missing.isEmpty else { return }
        isDownloadingMissing = true
        let downloader = self.downloader
        let store = self.store
        let external = UserDefaults.standard.bool(forKey: Self.saveExternalMediaKey)
        Task { [weak self] in
            var failed = 0
            for post in missing {
                if Task.isCancelled { break }
                do {
                    let saved = try await downloader.download(postID: post.id, savedAt: post.savedAt,
                                                              includeExternalImages: external)
                    try await store.update { $0.save(saved) }
                } catch {
                    failed += 1
                }
            }
            let downloaded = missing.count - failed
            await MainActor.run {
                guard let self = self else { return }
                self.isDownloadingMissing = false
                self.archivedPostCache = [:]
                self.objectWillChange.send()
                self.notice = failed == 0
                    ? "Downloaded \(downloaded) saved \(downloaded == 1 ? "post" : "posts")."
                    : "Downloaded \(downloaded) saved \(downloaded == 1 ? "post" : "posts"). \(failed) couldn't be downloaded: they may have been deleted, or Reddit may be refusing requests."
            }
        }
    }

    /// The offline copy of a saved post, if there is one.
    public func archivedPost(_ postID: String) -> SubredditPost? {
        let fullname = RedditFullname.post(postID)
        if let cached = archivedPostCache[fullname] {
            return cached
        }
        guard let data = archive.document(for: fullname),
              let pages = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let first = pages.first,
              let postPage = try? JSONSerialization.data(withJSONObject: first),
              let post = (try? API.makeDecoder().decode(ListingResponse<SubredditPost>.self, from: postPage))?
                .data?.children.first?.data else {
            return nil
        }
        archivedPostCache[fullname] = post
        return post
    }

    /// The comments saved with a post, for reading it offline.
    public func archivedComments(_ postID: String) -> [Comment]? {
        guard let data = archive.document(for: RedditFullname.post(postID)),
              let pages = try? API.makeDecoder().decode([ListingResponse<Comment>].self, from: data) else {
            return nil
        }
        return pages.last?.comments
    }

    /// The saved copy of an image in a saved post, to show instead of loading it again.
    public func localImage(for url: URL, postID: String) -> URL? {
        archive.localFile(for: url, postID: postID)
    }

    /// The saved copy of a Reddit video and, if it was found, its sound (Reddit keeps them in
    /// separate files).
    public func localVideo(for url: URL, postID: String) -> (video: URL, audio: URL?)? {
        guard let video = archive.localFile(for: url, postID: postID) else { return nil }
        let audio = PostDownloader.audioCandidates(forVideo: url).lazy
            .compactMap { self.archive.localFile(for: $0, postID: postID) }.first
        return (video, audio)
    }

    // MARK: - Saved comments

    public var savedComments: [SavedComment] { library.savedComments }

    public func unsave(comment id: String) {
        update { $0.unsave(comment: id) }
    }

    public func isSaved(_ comment: Comment) -> Bool {
        library.isSaved(comment: comment.id)
    }

    /// Bookmarks a comment on this Mac, or removes the bookmark.
    public func toggleSave(_ comment: Comment) {
        let fullname = RedditFullname.comment(comment.id)
        if isSaved(comment) {
            update { $0.unsave(comment: fullname) }
            return
        }
        let saved = SavedComment(id: fullname,
                                 subreddit: Self.subreddit(inPermalink: comment.permalink),
                                 author: comment.author,
                                 body: comment.body,
                                 permalink: comment.permalink,
                                 createdAt: comment.createdUtc,
                                 savedAt: Date())
        update { $0.save(saved) }
    }

    // MARK: - History

    public func hasVisited(_ post: SubredditPost) -> Bool {
        library.hasVisited(post: post.id)
    }

    public func recordVisit(_ post: SubredditPost) {
        let entry = HistoryEntry(id: post.id, subreddit: post.subreddit, title: post.title,
                                 permalink: post.permalink, visitedAt: Date())
        update { $0.recordVisit(entry) }
    }

    public var history: [HistoryEntry] { library.history }

    public var isHistoryEnabled: Bool { library.historyEnabled }

    /// Pausing history stops new visits being recorded; what's there stays until cleared.
    public func setHistoryEnabled(_ enabled: Bool) {
        update { $0.historyEnabled = enabled }
    }

    public func removeFromHistory(_ id: String) {
        update { $0.removeFromHistory(post: id) }
    }

    public func clearHistory() {
        update { $0.clearHistory() }
    }

    /// Clears what browsing leaves behind: reading history, recently visited subreddits,
    /// Reddit's cookies and cached responses. Subscriptions, groups and saved items stay.
    public func clearBrowsingData(localData: LocalDataStore = .shared, client: RedditClient = .shared) {
        clearHistory()
        localData.clearRecentlyVisited()
        Task { await client.clearCookiesAndCache() }
    }

    // MARK: - Import and export

    /// The whole library as JSON (subscriptions, groups, saved items, history). Offline copies
    /// of saved posts aren't included; they can be downloaded again after an import.
    public func exportData() async throws -> Data {
        try await store.exportData()
    }

    /// Adds what's new in `data` (an export from this app, Reddit's data-export CSVs, the old
    /// favorites file, or a list of subreddits) and says what was added in `notice`.
    public func importData(_ data: Data) async {
        do {
            let (summary, _) = try await store.importData(data)
            let message = Self.describe(summary)
            await MainActor.run { self.notice = message }
        } catch {
            let message = "Nothing was imported. \(Self.describe(error))"
            await MainActor.run { self.lastError = message }
        }
    }

    static func describe(_ summary: MergeSummary) -> String {
        if summary.isEmpty {
            return "Everything in that file is already in your library."
        }
        var parts: [String] = []
        func add(_ count: Int, _ one: String, _ many: String) {
            if count > 0 { parts.append("\(count) \(count == 1 ? one : many)") }
        }
        add(summary.subscriptions, "subscription", "subscriptions")
        add(summary.groups, "group", "groups")
        add(summary.groupMembers, "group member", "group members")
        add(summary.savedPosts, "saved post", "saved posts")
        add(summary.savedComments, "saved comment", "saved comments")
        add(summary.historyEntries, "history entry", "history entries")
        var message = "Added " + parts.joined(separator: ", ") + "."
        if summary.savedPosts > 0 {
            message += " Saved posts can be downloaded for offline reading from the Saved screen."
        }
        return message
    }

    // MARK: - Helpers

    private func update(_ change: @escaping @Sendable (inout Library) -> Void) {
        let store = self.store
        Task { [weak self] in
            do {
                try await store.update(change)
            } catch {
                let message = Self.describe(error)
                await MainActor.run { self?.lastError = message }
            }
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case LibraryStore.StoreError.readOnly:
            return "Your library was saved by a newer version of the app, so it can't be changed here."
        case LibraryTransfer.TransferError.nothingFound:
            return "The file didn't contain anything this app recognises: subscriptions, saved posts or a library export."
        case let LibraryTransfer.TransferError.newerVersion(version):
            return "The file was made by a newer version of the app (format \(version))."
        case let error as RedditClientError:
            return error.localizedDescription
        default:
            return error.localizedDescription
        }
    }

    static func subreddit(inPermalink permalink: String?) -> String? {
        guard let parts = permalink?.split(separator: "/"), parts.count >= 2, parts[0].lowercased() == "r" else {
            return nil
        }
        return String(parts[1])
    }
}
