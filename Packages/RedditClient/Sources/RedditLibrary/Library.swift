import Foundation

/// Everything the person keeps on this device instead of in a Reddit account: subscriptions,
/// groups, saved posts and comments, and read history.
///
/// A plain value: every change is a mutating method, and `LibraryStore` saves the result.
public struct Library: Codable, Hashable, Sendable {
    /// Kept sorted by name, ignoring case.
    public private(set) var subscriptions: [LibrarySubreddit] = []
    public private(set) var groups: [SubredditGroup] = []
    /// Newest first.
    public private(set) var savedPosts: [SavedPost] = []
    /// Newest first.
    public private(set) var savedComments: [SavedComment] = []
    /// Most recently visited first.
    public private(set) var history: [HistoryEntry] = []
    /// When false, visits are not recorded.
    public var historyEnabled: Bool = true
    /// The most history entries kept; older ones are dropped.
    public var historyLimit: Int = 5_000 {
        didSet { trimHistory() }
    }

    public init() {}

    // MARK: - Subscriptions

    public func isSubscribed(to name: String) -> Bool {
        let key = SubredditName.key(SubredditName.normalize(name) ?? name)
        return subscriptions.contains { $0.id == key }
    }

    /// Adds `name`, cleaned up first. Returns false if it isn't a valid name or is already there.
    @discardableResult
    public mutating func subscribe(to name: String, iconURL: URL? = nil, at date: Date) -> Bool {
        guard let clean = SubredditName.normalize(name), !isSubscribed(to: clean) else {
            return false
        }
        subscriptions.append(LibrarySubreddit(name: clean, iconURL: iconURL, addedAt: date))
        sortSubscriptions()
        return true
    }

    @discardableResult
    public mutating func unsubscribe(from name: String) -> Bool {
        let key = SubredditName.key(SubredditName.normalize(name) ?? name)
        let before = subscriptions.count
        subscriptions.removeAll { $0.id == key }
        return subscriptions.count != before
    }

    /// Updates the stored icon, for example after the subreddit's about page loads.
    public mutating func setIcon(_ url: URL?, for name: String) {
        let key = SubredditName.key(SubredditName.normalize(name) ?? name)
        if let index = subscriptions.firstIndex(where: { $0.id == key }) {
            subscriptions[index].iconURL = url
        }
    }

    private mutating func sortSubscriptions() {
        subscriptions.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Groups

    /// Creates a group and returns its id. Invalid and repeated subreddit names are dropped.
    @discardableResult
    public mutating func createGroup(named name: String, subreddits: [String] = [], id: UUID = UUID()) -> UUID {
        groups.append(SubredditGroup(id: id, name: Self.groupName(name), subreddits: Self.cleanNames(subreddits)))
        return id
    }

    public mutating func renameGroup(_ id: UUID, to name: String) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].name = Self.groupName(name)
    }

    public mutating func deleteGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
    }

    @discardableResult
    public mutating func add(_ subreddit: String, toGroup id: UUID) -> Bool {
        guard let index = groups.firstIndex(where: { $0.id == id }),
              let clean = SubredditName.normalize(subreddit) else { return false }
        let key = SubredditName.key(clean)
        guard !groups[index].subreddits.contains(where: { SubredditName.key($0) == key }) else { return false }
        groups[index].subreddits.append(clean)
        return true
    }

    public mutating func remove(_ subreddit: String, fromGroup id: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        let key = SubredditName.key(SubredditName.normalize(subreddit) ?? subreddit)
        groups[index].subreddits.removeAll { SubredditName.key($0) == key }
    }

    static func groupName(_ name: String) -> String {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Sanitize.nameLimit))
        return trimmed.isEmpty ? "Untitled group" : trimmed
    }

    static func cleanNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.compactMap(SubredditName.normalize).filter { seen.insert(SubredditName.key($0)).inserted }
    }

    // MARK: - Saved

    public func isSaved(post id: String) -> Bool {
        let fullname = RedditFullname.post(id)
        return savedPosts.contains { $0.id == fullname }
    }

    public func isSaved(comment id: String) -> Bool {
        let fullname = RedditFullname.comment(id)
        return savedComments.contains { $0.id == fullname }
    }

    /// Saves `post`. If it is already saved, its details are refreshed from `post` (keeping
    /// anything `post` leaves blank) and it keeps its place and save date.
    public mutating func save(_ post: SavedPost) {
        guard post.isValid else { return }
        if let index = savedPosts.firstIndex(where: { $0.id == post.id }) {
            var updated = post.filled(from: savedPosts[index])
            updated.savedAt = savedPosts[index].savedAt
            savedPosts[index] = updated
        } else {
            savedPosts.insert(post, at: insertionIndex(in: savedPosts.map(\.savedAt), for: post.savedAt))
        }
    }

    /// Saves `comment`, refreshing it the same way as `save(_:)` for posts.
    public mutating func save(_ comment: SavedComment) {
        guard comment.isValid else { return }
        if let index = savedComments.firstIndex(where: { $0.id == comment.id }) {
            var updated = comment.filled(from: savedComments[index])
            updated.savedAt = savedComments[index].savedAt
            savedComments[index] = updated
        } else {
            savedComments.insert(comment, at: insertionIndex(in: savedComments.map(\.savedAt), for: comment.savedAt))
        }
    }

    public mutating func unsave(post id: String) {
        let fullname = RedditFullname.post(id)
        savedPosts.removeAll { $0.id == fullname }
    }

    public mutating func unsave(comment id: String) {
        let fullname = RedditFullname.comment(id)
        savedComments.removeAll { $0.id == fullname }
    }

    /// Where an item saved at `date` goes in a newest-first list.
    private func insertionIndex(in dates: [Date], for date: Date) -> Int {
        dates.firstIndex(where: { $0 <= date }) ?? dates.count
    }

    // MARK: - History

    public func hasVisited(post id: String) -> Bool {
        let fullname = RedditFullname.post(id)
        return history.contains { $0.id == fullname }
    }

    /// Records a visit, moving the post to the top if it was already there. Does nothing while
    /// history is paused.
    public mutating func recordVisit(_ entry: HistoryEntry) {
        guard historyEnabled, entry.isValid else { return }
        var entry = entry
        if let index = history.firstIndex(where: { $0.id == entry.id }) {
            let earlier = history.remove(at: index)
            entry = entry.filled(from: earlier)
            entry.visitedAt = max(entry.visitedAt, earlier.visitedAt)
        }
        history.insert(entry, at: history.firstIndex(where: { $0.visitedAt <= entry.visitedAt }) ?? history.count)
        trimHistory()
    }

    public mutating func removeFromHistory(post id: String) {
        let fullname = RedditFullname.post(id)
        history.removeAll { $0.id == fullname }
    }

    public mutating func clearHistory() {
        history.removeAll()
    }

    private mutating func trimHistory() {
        let limit = max(0, historyLimit)
        if history.count > limit {
            history.removeLast(history.count - limit)
        }
    }

    // MARK: - Merging

    /// Adds everything from `other` that isn't here yet, for imports. Nothing already here is
    /// removed or replaced: existing subscriptions, groups and saved items keep their dates and
    /// details, with blanks filled in from `other`.
    public mutating func merge(_ other: Library) -> MergeSummary {
        var summary = MergeSummary()

        for subreddit in other.subscriptions {
            if let index = subscriptions.firstIndex(where: { $0.id == subreddit.id }) {
                if subscriptions[index].iconURL == nil {
                    subscriptions[index].iconURL = subreddit.iconURL
                }
            } else if subreddit.isValid {
                subscriptions.append(subreddit)
                summary.subscriptions += 1
            }
        }
        sortSubscriptions()

        for group in other.groups {
            let nameKey = group.name.lowercased()
            if let index = groups.firstIndex(where: { $0.id == group.id || $0.name.lowercased() == nameKey }) {
                for subreddit in group.subreddits where add(subreddit, toGroup: groups[index].id) {
                    summary.groupMembers += 1
                }
            } else {
                createGroup(named: group.name, subreddits: group.subreddits, id: group.id)
                summary.groups += 1
            }
        }

        for post in other.savedPosts where post.isValid {
            if let index = savedPosts.firstIndex(where: { $0.id == post.id }) {
                savedPosts[index] = savedPosts[index].filled(from: post)
            } else {
                save(post)
                summary.savedPosts += 1
            }
        }
        for comment in other.savedComments where comment.isValid {
            if let index = savedComments.firstIndex(where: { $0.id == comment.id }) {
                savedComments[index] = savedComments[index].filled(from: comment)
            } else {
                save(comment)
                summary.savedComments += 1
            }
        }

        for entry in other.history where entry.isValid {
            if let index = history.firstIndex(where: { $0.id == entry.id }) {
                if entry.visitedAt > history[index].visitedAt {
                    let merged = history.remove(at: index).filled(from: entry)
                    var moved = merged
                    moved.visitedAt = entry.visitedAt
                    history.insert(moved, at: history.firstIndex(where: { $0.visitedAt <= moved.visitedAt }) ?? history.count)
                } else {
                    history[index] = history[index].filled(from: entry)
                }
            } else {
                history.insert(entry, at: history.firstIndex(where: { $0.visitedAt <= entry.visitedAt }) ?? history.count)
                summary.historyEntries += 1
            }
        }
        trimHistory()
        return summary
    }
}

/// How much an import added.
public struct MergeSummary: Equatable, Sendable {
    public var subscriptions = 0
    public var groups = 0
    public var groupMembers = 0
    public var savedPosts = 0
    public var savedComments = 0
    public var historyEntries = 0

    public init() {}

    public var isEmpty: Bool { self == MergeSummary() }
}

// MARK: - Filling blanks

extension SavedPost {
    /// This post with any missing details taken from `other`.
    func filled(from other: SavedPost) -> SavedPost {
        var result = self
        result.subreddit = subreddit ?? other.subreddit
        result.title = title ?? other.title
        result.author = author ?? other.author
        result.permalink = permalink ?? other.permalink
        result.url = url ?? other.url
        result.thumbnail = thumbnail ?? other.thumbnail
        result.createdAt = createdAt ?? other.createdAt
        return result
    }
}

extension SavedComment {
    func filled(from other: SavedComment) -> SavedComment {
        var result = self
        result.subreddit = subreddit ?? other.subreddit
        result.author = author ?? other.author
        result.body = body ?? other.body
        result.postTitle = postTitle ?? other.postTitle
        result.permalink = permalink ?? other.permalink
        result.createdAt = createdAt ?? other.createdAt
        return result
    }
}

extension HistoryEntry {
    func filled(from other: HistoryEntry) -> HistoryEntry {
        var result = self
        result.subreddit = subreddit ?? other.subreddit
        result.title = title ?? other.title
        result.permalink = permalink ?? other.permalink
        return result
    }
}

// MARK: - Reading files

extension Library {
    enum CodingKeys: String, CodingKey {
        case subscriptions, groups, savedPosts, savedComments, history, historyEnabled, historyLimit
    }

    /// Any field may be missing, so files from earlier versions, or edited by hand, still open.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Items that fail their checks, and repeats, are dropped rather than failing the file.
        subscriptions = Self.unique(try container.decodeIfPresent([LibrarySubreddit].self, forKey: .subscriptions) ?? [],
                                    valid: \.isValid)
        groups = Self.unique(try container.decodeIfPresent([SubredditGroup].self, forKey: .groups) ?? [], valid: { _ in true })
        savedPosts = Self.unique(try container.decodeIfPresent([SavedPost].self, forKey: .savedPosts) ?? [], valid: \.isValid)
            .sorted { $0.savedAt > $1.savedAt }
        savedComments = Self.unique(try container.decodeIfPresent([SavedComment].self, forKey: .savedComments) ?? [],
                                    valid: \.isValid)
            .sorted { $0.savedAt > $1.savedAt }
        history = Self.unique(try container.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? [], valid: \.isValid)
            .sorted { $0.visitedAt > $1.visitedAt }
        historyEnabled = try container.decodeIfPresent(Bool.self, forKey: .historyEnabled) ?? true
        historyLimit = min(max(try container.decodeIfPresent(Int.self, forKey: .historyLimit) ?? 5_000, 0), 100_000)
        sortSubscriptions()
        trimHistory()
    }

    /// `items` without invalid ones and without repeated ids, first one kept.
    private static func unique<Item: Identifiable>(_ items: [Item], valid: (Item) -> Bool) -> [Item] where Item.ID: Hashable {
        var seen = Set<Item.ID>()
        return items.filter { valid($0) && seen.insert($0.id).inserted }
    }
}
