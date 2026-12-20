import Foundation
import RedditClient

/// Saves a whole post for reading offline: the post, its comments, the images Reddit hosts for
/// it (the post's own image, preview images and gallery images) and its Reddit video.
///
/// Only Reddit's own servers are contacted, unless `includeExternalImages` is set: then an
/// image the post links to on another site (such as Imgur) is saved too.
public struct PostDownloader: Sendable {
    public let client: RedditClient
    public let archive: SavedPostArchive
    /// The most images saved for one post.
    public var maxMedia = 40
    public var maxImageBytes = 25_000_000
    public var maxVideoBytes = 300_000_000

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
    public func download(postID: String, commentSort: String = "top", savedAt: Date,
                         includeExternalImages: Bool = false) async throws -> SavedPost {
        guard let fullname = Sanitize.fullname(postID, kind: "t3_") else { throw DownloadError.invalidPostID }
        let id = String(fullname.dropFirst(3))
        let sort = commentSort.range(of: #"^[a-z]{1,20}$"#, options: .regularExpression) != nil ? commentSort : "top"

        let document = try await client.get(path: "comments/\(id)", query: ["limit": "500", "sort": sort])
        guard let post = Self.postData(in: document), (post["id"] as? String)?.lowercased() == id else {
            throw DownloadError.unexpectedResponse
        }

        var files: [URL: URL] = [:]
        defer {
            // Files that weren't moved into the archive (after an error or cancellation).
            for file in files.values {
                try? FileManager.default.removeItem(at: file)
            }
        }
        func fetch(_ url: URL, _ kind: MediaDownloader.Kind, maxBytes: Int) async throws -> Bool {
            try Task.checkCancellation()
            guard files[url] == nil else { return true }
            do {
                files[url] = try await client.media.download(url, kind: kind, maxBytes: maxBytes)
                return true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A missing image or video doesn't stop the post being saved.
                return false
            }
        }

        for url in Self.mediaURLs(in: post).prefix(maxMedia) {
            _ = try await fetch(url, .redditMedia, maxBytes: maxImageBytes)
        }
        if let video = Self.videoURL(in: post), try await fetch(video, .redditMedia, maxBytes: maxVideoBytes) {
            // Reddit keeps a video's sound in a separate file; its name varies.
            for audio in Self.audioCandidates(forVideo: video) {
                if try await fetch(audio, .redditMedia, maxBytes: maxVideoBytes) { break }
            }
        }
        if includeExternalImages, let image = Self.externalImageURL(in: post) {
            _ = try await fetch(image, .externalImage, maxBytes: maxImageBytes)
        }

        try await archive.store(postID: fullname, document: document, mediaFiles: files)
        files = [:]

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

    /// The post's Reddit video (video only: Reddit serves the sound separately), from the post
    /// or the post it was crossposted from.
    static func videoURL(in post: [String: Any]) -> URL? {
        var sources = [post]
        if let parents = post["crosspost_parent_list"] as? [[String: Any]] {
            sources += parents
        }
        for source in sources {
            for key in ["secure_media", "media"] {
                if let media = source[key] as? [String: Any],
                   let video = media["reddit_video"] as? [String: Any],
                   let raw = video["fallback_url"] as? String,
                   let url = URL(string: raw.replacingOccurrences(of: "&amp;", with: "&")),
                   RedditClient.isRedditMediaURL(url) {
                    return url
                }
            }
        }
        return nil
    }

    /// Where a Reddit video's sound may be: next to the video, under one of a few names.
    /// `https://v.redd.it/abc/DASH_720.mp4?source=fallback` → `https://v.redd.it/abc/DASH_AUDIO_128.mp4`…
    public static func audioCandidates(forVideo video: URL) -> [URL] {
        guard var components = URLComponents(url: video, resolvingAgainstBaseURL: false) else { return [] }
        components.query = nil
        components.fragment = nil
        guard let base = components.url?.deletingLastPathComponent() else { return [] }
        return ["DASH_AUDIO_128.mp4", "DASH_AUDIO_64.mp4", "DASH_audio.mp4"].map {
            base.appendingPathComponent($0)
        }
    }

    /// An image the post links to on another site, if the link looks like an image file.
    static func externalImageURL(in post: [String: Any]) -> URL? {
        guard let raw = post["url"] as? String,
              let url = URL(string: raw.replacingOccurrences(of: "&amp;", with: "&")),
              !RedditClient.isRedditMediaURL(url),
              MediaDownloader.isAllowed(url, kind: .externalImage),
              ["jpg", "jpeg", "png", "gif", "webp"].contains(url.pathExtension.lowercased()) else {
            return nil
        }
        return url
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
