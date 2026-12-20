import Foundation
import RedditClient

/// Saves a whole post for reading offline: the post, its comments, and the images Reddit
/// hosts for it (the post's own image, preview images and gallery images).
///
/// Only Reddit's own servers are contacted. Images on other sites and videos are not
/// downloaded yet; the saved post still links to them.
public struct PostDownloader: Sendable {
    public let client: RedditClient
    public let archive: SavedPostArchive
    /// The most images saved for one post.
    public var maxMedia = 40

    public init(client: RedditClient, archive: SavedPostArchive) {
        self.client = client
        self.archive = archive
    }

    public enum DownloadError: Error, Equatable, Sendable {
        case invalidPostID
        /// Reddit's answer didn't contain the post that was asked for.
        case unexpectedResponse
    }

    /// Downloads post `postID` (with or without `t3_`) and its comments, stores them, and
    /// returns the details to keep in the library. Images that fail to download are skipped;
    /// if the post itself can't be fetched, nothing is stored and the error is thrown.
    public func download(postID: String, commentSort: String = "top", savedAt: Date) async throws -> SavedPost {
        guard let fullname = Sanitize.fullname(postID, kind: "t3_") else { throw DownloadError.invalidPostID }
        let id = String(fullname.dropFirst(3))
        let sort = commentSort.range(of: #"^[a-z]{1,20}$"#, options: .regularExpression) != nil ? commentSort : "top"

        let document = try await client.get(path: "comments/\(id)", query: ["limit": "500", "sort": sort])
        guard let post = Self.postData(in: document), (post["id"] as? String)?.lowercased() == id else {
            throw DownloadError.unexpectedResponse
        }

        var media: [URL: Data] = [:]
        for url in Self.mediaURLs(in: post).prefix(maxMedia) {
            try Task.checkCancellation()
            if let data = try? await client.getMedia(url) {
                media[url] = data
            }
        }
        try await archive.store(postID: fullname, document: document, media: media)

        return SavedPost(id: fullname,
                         subreddit: post["subreddit"] as? String,
                         title: post["title"] as? String,
                         author: post["author"] as? String,
                         permalink: post["permalink"] as? String,
                         url: post["url"] as? String,
                         thumbnail: post["thumbnail"] as? String,
                         createdAt: (post["created_utc"] as? Double).map(Date.init(timeIntervalSince1970:)),
                         savedAt: savedAt)
    }

    // MARK: - Reading Reddit's answer

    /// The post's fields from a comments page: `[ {post listing}, {comments listing} ]`.
    static func postData(in document: Data) -> [String: Any]? {
        guard let pages = try? JSONSerialization.jsonObject(with: document) as? [Any],
              let listing = pages.first as? [String: Any],
              let data = listing["data"] as? [String: Any],
              let children = data["children"] as? [[String: Any]],
              let first = children.first,
              first["kind"] as? String == "t3" else {
            return nil
        }
        return first["data"] as? [String: Any]
    }

    /// Every Reddit-hosted image in the post, in order, without repeats. Reddit escapes `&` as
    /// `&amp;` in these addresses unless asked not to, so that is undone first.
    static func mediaURLs(in post: [String: Any]) -> [URL] {
        var candidates: [String] = []
        if let url = post["url"] as? String { candidates.append(url) }
        if let preview = post["preview"] as? [String: Any], let images = preview["images"] as? [[String: Any]] {
            for image in images {
                if let source = image["source"] as? [String: Any], let url = source["url"] as? String {
                    candidates.append(url)
                }
            }
        }
        if let metadata = post["media_metadata"] as? [String: Any] {
            // Keep the gallery's order when Reddit gives it.
            var keys = metadata.keys.sorted()
            if let gallery = post["gallery_data"] as? [String: Any], let items = gallery["items"] as? [[String: Any]] {
                let ordered = items.compactMap { $0["media_id"] as? String }
                keys = ordered + keys.filter { !ordered.contains($0) }
            }
            for key in keys {
                if let item = metadata[key] as? [String: Any], let source = item["s"] as? [String: Any],
                   let url = source["u"] as? String {
                    candidates.append(url)
                }
            }
        }
        if let thumbnail = post["thumbnail"] as? String { candidates.append(thumbnail) }

        var seen = Set<String>()
        return candidates.compactMap { raw in
            let unescaped = raw.replacingOccurrences(of: "&amp;", with: "&")
            guard let link = Sanitize.image(unescaped), seen.insert(link).inserted else { return nil }
            return URL(string: link)
        }
    }
}
