import Foundation

/// A subreddit the person follows on this device.
public struct LibrarySubreddit: Codable, Hashable, Sendable, Identifiable {
    public var id: String { SubredditName.key(name) }
    public var name: String
    public var iconURL: URL?
    public var addedAt: Date

    public init(name: String, iconURL: URL? = nil, addedAt: Date) {
        self.name = name
        self.iconURL = iconURL
        self.addedAt = addedAt
    }
}

/// A named set of subreddits read together as one feed: the local stand-in for a multireddit.
public struct SubredditGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var subreddits: [String]

    public init(id: UUID = UUID(), name: String, subreddits: [String] = []) {
        self.id = id
        self.name = name
        self.subreddits = subreddits
    }
}

/// A post saved on this device. Imported posts may know only their id and permalink until
/// they are opened, so most fields are optional.
public struct SavedPost: Codable, Hashable, Sendable, Identifiable {
    /// The post's fullname, `t3_<id>`.
    public var id: String
    public var subreddit: String?
    public var title: String?
    public var author: String?
    public var permalink: String?
    public var url: String?
    public var thumbnail: String?
    public var createdAt: Date?
    public var savedAt: Date

    public init(id: String, subreddit: String? = nil, title: String? = nil, author: String? = nil,
                permalink: String? = nil, url: String? = nil, thumbnail: String? = nil,
                createdAt: Date? = nil, savedAt: Date) {
        self.id = RedditFullname.post(id)
        self.subreddit = subreddit
        self.title = title
        self.author = author
        self.permalink = permalink
        self.url = url
        self.thumbnail = thumbnail
        self.createdAt = createdAt
        self.savedAt = savedAt
    }
}

/// A comment saved on this device.
public struct SavedComment: Codable, Hashable, Sendable, Identifiable {
    /// The comment's fullname, `t1_<id>`.
    public var id: String
    public var subreddit: String?
    public var author: String?
    public var body: String?
    public var postTitle: String?
    public var permalink: String?
    public var createdAt: Date?
    public var savedAt: Date

    public init(id: String, subreddit: String? = nil, author: String? = nil, body: String? = nil,
                postTitle: String? = nil, permalink: String? = nil, createdAt: Date? = nil, savedAt: Date) {
        self.id = RedditFullname.comment(id)
        self.subreddit = subreddit
        self.author = author
        self.body = body
        self.postTitle = postTitle
        self.permalink = permalink
        self.createdAt = createdAt
        self.savedAt = savedAt
    }
}

/// A post the person opened.
public struct HistoryEntry: Codable, Hashable, Sendable, Identifiable {
    /// The post's fullname, `t3_<id>`.
    public var id: String
    public var subreddit: String?
    public var title: String?
    public var permalink: String?
    public var visitedAt: Date

    public init(id: String, subreddit: String? = nil, title: String? = nil, permalink: String? = nil, visitedAt: Date) {
        self.id = RedditFullname.post(id)
        self.subreddit = subreddit
        self.title = title
        self.permalink = permalink
        self.visitedAt = visitedAt
    }
}
