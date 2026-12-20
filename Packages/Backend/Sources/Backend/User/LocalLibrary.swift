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

    @Published public private(set) var library = Library()
    /// Posts being downloaded for saving, by fullname (`t3_<id>`).
    @Published public private(set) var downloading: Set<String> = []
    /// The last thing that went wrong, worded for the person. Cleared by `dismissError()`.
    @Published public private(set) var lastError: String?
    /// Anything to tell the person about opening the library (see `LibraryStore.OpenNote`).
    @Published public private(set) var openNote: LibraryStore.OpenNote?

    public let store: LibraryStore
    public let archive: SavedPostArchive
    private let downloader: PostDownloader
    private var archivedPostCache: [String: SubredditPost] = [:]
    private var observation: Task<Void, Never>?

    public init(store: LibraryStore? = nil, archive: SavedPostArchive? = nil, client: RedditClient = .shared) {
        let fileURL = (try? LibraryStore.defaultFileURL())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("RedditOS/library.json")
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
        Task { [weak self] in
            var failure: String?
            do {
                let saved = try await downloader.download(postID: fullname, commentSort: commentSort, savedAt: Date())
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

    // MARK: - Saved comments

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
