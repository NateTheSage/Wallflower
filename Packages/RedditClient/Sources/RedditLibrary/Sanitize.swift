import Foundation

/// Checks for everything stored in the library. Library files can come from anywhere (an
/// export someone shared, a hand-edited file), so every field that later becomes a link, an
/// image or a request is checked on the way in, and anything that fails is dropped.
enum Sanitize {
    /// A Reddit fullname such as `t3_abc123`, or nil if the id isn't one. Reddit ids are short
    /// lowercase base-36 strings.
    static func fullname(_ raw: String, kind: String) -> String? {
        let full = kind == "t3_" ? RedditFullname.post(raw) : RedditFullname.comment(raw)
        let body = full.dropFirst(kind.count).lowercased()
        guard body.range(of: #"^[a-z0-9]{1,16}$"#, options: .regularExpression) != nil else { return nil }
        return kind + body
    }

    /// A path on reddit.com such as `/r/swift/comments/abc/title/`, or nil. Only subreddit and
    /// user paths made of plain URL characters pass, so the path can't change where a link goes.
    static func permalink(_ raw: String?) -> String? {
        guard var path = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return nil }
        path = path.removingPercentEncoding ?? path
        if !path.hasPrefix("/") { path = "/" + path }
        let lower = path.lowercased()
        guard lower.hasPrefix("/r/") || lower.hasPrefix("/u/") || lower.hasPrefix("/user/"),
              path.range(of: #"^/[A-Za-z0-9_\-./~]+$"#, options: .regularExpression) != nil,
              !path.contains(".."), !path.contains("//"),
              path.count <= 512 else {
            return nil
        }
        return path
    }

    /// A web link a post points to: http or https with a host and no user name or password.
    static func webLink(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), raw.count <= 2_048,
              let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else {
            return nil
        }
        return url.absoluteString
    }

    /// An image the app may load by itself: https and hosted by Reddit. Anything else could be
    /// used to track the person or to reach devices on their network.
    static func image(_ raw: String?) -> String? {
        guard let link = webLink(raw), let components = URLComponents(string: link),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased() else {
            return nil
        }
        let redditHosts = ["redd.it", "redditmedia.com", "redditstatic.com", "reddit.com"]
        guard redditHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return link
    }

    static func imageURL(_ url: URL?) -> URL? {
        image(url?.absoluteString).flatMap(URL.init(string:))
    }

    static func subreddit(_ raw: String?) -> String? {
        raw.flatMap(SubredditName.normalize)
    }

    /// Text cut to `limit` characters, or nil if empty.
    static func text(_ raw: String?, limit: Int) -> String? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        return raw.count > limit ? String(raw.prefix(limit)) : raw
    }

    static let titleLimit = 1_000
    static let nameLimit = 100
    static let bodyLimit = 40_000
}
