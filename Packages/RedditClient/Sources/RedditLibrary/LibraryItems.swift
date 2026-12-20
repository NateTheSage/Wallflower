import Foundation
import RedditClient

// Every item checks its fields as it is made or read from a file (see `Sanitize`). An item
// whose id or name fails the check is marked invalid, and `Library` leaves it out.

/// A subreddit the person follows on this device.
public struct LibrarySubreddit: Codable, Hashable, Sendable, Identifiable {
    public var id: String { SubredditName.key(name) }
    public private(set) var name: String
    /// Only Reddit-hosted https images are kept.
    public internal(set) var iconURL: URL? {
        didSet { if iconURL != nil, Sanitize.imageURL(iconURL) == nil { iconURL = nil } }
    }
    public internal(set) var addedAt: Date

    public init(name: String, iconURL: URL? = nil, addedAt: Date) {
        self.name = SubredditName.normalize(name) ?? ""
        self.iconURL = Sanitize.imageURL(iconURL)
        self.addedAt = addedAt
    }

    var isValid: Bool { !name.isEmpty }

    enum CodingKeys: String, CodingKey { case name, iconURL, addedAt }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let icon = try? container.decodeIfPresent(String.self, forKey: .iconURL)
        self.init(name: try container.decode(String.self, forKey: .name),
                  iconURL: icon.flatMap(URL.init(string:)),
                  addedAt: try container.decode(Date.self, forKey: .addedAt))
    }
}

/// A named set of subreddits read together as one feed: the local stand-in for a multireddit.
public struct SubredditGroup: Codable, Hashable, Sendable, Identifiable {
    public internal(set) var id: UUID
    public internal(set) var name: String
    public internal(set) var subreddits: [String]

    public init(id: UUID = UUID(), name: String, subreddits: [String] = []) {
        self.id = id
        self.name = Library.groupName(name)
        self.subreddits = Library.cleanNames(subreddits)
    }

    enum CodingKeys: String, CodingKey { case id, name, subreddits }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decode(UUID.self, forKey: .id),
                  name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
                  subreddits: try container.decodeIfPresent([String].self, forKey: .subreddits) ?? [])
    }
}

/// A post saved on this device. Imported posts may know only their id and permalink until
/// they are opened, so most fields are optional.
public struct SavedPost: Codable, Hashable, Sendable, Identifiable {
    /// The post's fullname, `t3_<id>`.
    public private(set) var id: String
    public internal(set) var subreddit: String?
    public internal(set) var title: String?
    public internal(set) var author: String?
    /// A path on reddit.com, such as `/r/swift/comments/abc/title/`.
    public internal(set) var permalink: String?
    /// Where a link post points: http or https only.
    public internal(set) var url: String?
    /// Only Reddit-hosted https images are kept.
    public internal(set) var thumbnail: String?
    public internal(set) var createdAt: Date?
    public internal(set) var savedAt: Date

    public init(id: String, subreddit: String? = nil, title: String? = nil, author: String? = nil,
                permalink: String? = nil, url: String? = nil, thumbnail: String? = nil,
                createdAt: Date? = nil, savedAt: Date) {
        self.id = Sanitize.fullname(id, kind: "t3_") ?? ""
        self.subreddit = Sanitize.subreddit(subreddit)
        self.title = Sanitize.text(title, limit: Sanitize.titleLimit)
        self.author = Sanitize.text(author, limit: Sanitize.nameLimit)
        self.permalink = Sanitize.permalink(permalink)
        self.url = Sanitize.webLink(url)
        self.thumbnail = Sanitize.image(thumbnail)
        self.createdAt = createdAt
        self.savedAt = savedAt
    }

    var isValid: Bool { !id.isEmpty }

    /// The post's page on reddit.com.
    public var redditURL: URL? { permalink.flatMap(RedditWebLink.url(forPath:)) }

    enum CodingKeys: String, CodingKey {
        case id, subreddit, title, author, permalink, url, thumbnail, createdAt, savedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  subreddit: try? c.decodeIfPresent(String.self, forKey: .subreddit),
                  title: try? c.decodeIfPresent(String.self, forKey: .title),
                  author: try? c.decodeIfPresent(String.self, forKey: .author),
                  permalink: try? c.decodeIfPresent(String.self, forKey: .permalink),
                  url: try? c.decodeIfPresent(String.self, forKey: .url),
                  thumbnail: try? c.decodeIfPresent(String.self, forKey: .thumbnail),
                  createdAt: try? c.decodeIfPresent(Date.self, forKey: .createdAt),
                  savedAt: try c.decode(Date.self, forKey: .savedAt))
    }
}

/// A comment saved on this device.
public struct SavedComment: Codable, Hashable, Sendable, Identifiable {
    /// The comment's fullname, `t1_<id>`.
    public private(set) var id: String
    public internal(set) var subreddit: String?
    public internal(set) var author: String?
    public internal(set) var body: String?
    public internal(set) var postTitle: String?
    /// A path on reddit.com.
    public internal(set) var permalink: String?
    public internal(set) var createdAt: Date?
    public internal(set) var savedAt: Date

    public init(id: String, subreddit: String? = nil, author: String? = nil, body: String? = nil,
                postTitle: String? = nil, permalink: String? = nil, createdAt: Date? = nil, savedAt: Date) {
        self.id = Sanitize.fullname(id, kind: "t1_") ?? ""
        self.subreddit = Sanitize.subreddit(subreddit)
        self.author = Sanitize.text(author, limit: Sanitize.nameLimit)
        self.body = Sanitize.text(body, limit: Sanitize.bodyLimit)
        self.postTitle = Sanitize.text(postTitle, limit: Sanitize.titleLimit)
        self.permalink = Sanitize.permalink(permalink)
        self.createdAt = createdAt
        self.savedAt = savedAt
    }

    var isValid: Bool { !id.isEmpty }

    /// The comment's page on reddit.com.
    public var redditURL: URL? { permalink.flatMap(RedditWebLink.url(forPath:)) }

    enum CodingKeys: String, CodingKey {
        case id, subreddit, author, body, postTitle, permalink, createdAt, savedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  subreddit: try? c.decodeIfPresent(String.self, forKey: .subreddit),
                  author: try? c.decodeIfPresent(String.self, forKey: .author),
                  body: try? c.decodeIfPresent(String.self, forKey: .body),
                  postTitle: try? c.decodeIfPresent(String.self, forKey: .postTitle),
                  permalink: try? c.decodeIfPresent(String.self, forKey: .permalink),
                  createdAt: try? c.decodeIfPresent(Date.self, forKey: .createdAt),
                  savedAt: try c.decode(Date.self, forKey: .savedAt))
    }
}

/// A post the person opened.
public struct HistoryEntry: Codable, Hashable, Sendable, Identifiable {
    /// The post's fullname, `t3_<id>`.
    public private(set) var id: String
    public internal(set) var subreddit: String?
    public internal(set) var title: String?
    /// A path on reddit.com.
    public internal(set) var permalink: String?
    public internal(set) var visitedAt: Date

    public init(id: String, subreddit: String? = nil, title: String? = nil, permalink: String? = nil, visitedAt: Date) {
        self.id = Sanitize.fullname(id, kind: "t3_") ?? ""
        self.subreddit = Sanitize.subreddit(subreddit)
        self.title = Sanitize.text(title, limit: Sanitize.titleLimit)
        self.permalink = Sanitize.permalink(permalink)
        self.visitedAt = visitedAt
    }

    var isValid: Bool { !id.isEmpty }

    /// The post's page on reddit.com.
    public var redditURL: URL? { permalink.flatMap(RedditWebLink.url(forPath:)) }

    enum CodingKeys: String, CodingKey { case id, subreddit, title, permalink, visitedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  subreddit: try? c.decodeIfPresent(String.self, forKey: .subreddit),
                  title: try? c.decodeIfPresent(String.self, forKey: .title),
                  permalink: try? c.decodeIfPresent(String.self, forKey: .permalink),
                  visitedAt: try c.decode(Date.self, forKey: .visitedAt))
    }
}
