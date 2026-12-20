import Foundation

/// Cleans up subreddit names typed or pasted in any common form.
public enum SubredditName {
    /// Returns the bare subreddit name from `swift`, `r/swift`, `/r/swift/`,
    /// `https://www.reddit.com/r/swift/hot` and similar, or nil if it isn't a valid name.
    /// Letter case is kept as given, since Reddit shows names that way.
    public static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: #"^(https?://)?([a-z]+\.)?reddit\.com"#,
                                  options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
        }
        while text.hasPrefix("/") { text.removeFirst() }
        if text.lowercased().hasPrefix("r/") {
            text.removeFirst(2)
        }
        if let slash = text.firstIndex(of: "/") {
            text = String(text[..<slash])
        }
        return isValid(text) ? text : nil
    }

    /// Reddit names are 2 to 21 letters, digits or underscores, not starting with an underscore.
    /// User profile subreddits (`u_name`) can be slightly longer.
    public static func isValid(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9][A-Za-z0-9_]{1,22}$"#, options: .regularExpression) != nil
    }

    /// The key two names are compared by: Reddit names are case-insensitive.
    public static func key(_ name: String) -> String {
        name.lowercased()
    }

    /// Every valid subreddit name in a pasted list. Names can be separated by new lines, commas,
    /// spaces or `+` (as in `r/swift+iosprogramming`). Duplicates are dropped, first one wins.
    public static func parseList(_ text: String) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "," || $0 == " " || $0 == "\t" }) {
            var token = String(line)
            // A combined feed link: keep the part after r/ and split it on +.
            var prefix = ""
            if let range = token.range(of: #"^.*?r/"#, options: [.regularExpression, .caseInsensitive]) {
                prefix = "r/"
                token.removeSubrange(range)
            }
            if let slash = token.firstIndex(of: "/") {
                token = String(token[..<slash])
            }
            for part in token.split(separator: "+") {
                guard let name = normalize(prefix + part), seen.insert(key(name)).inserted else { continue }
                names.append(name)
            }
        }
        return names
    }
}

/// Reddit identifies posts as `t3_<id>` and comments as `t1_<id>` (its "fullnames").
public enum RedditFullname {
    public static func post(_ id: String) -> String { prefixed(id, kind: "t3_") }
    public static func comment(_ id: String) -> String { prefixed(id, kind: "t1_") }

    /// `id` as a post fullname, or nil if it isn't a plain Reddit id. Safe to put in a path.
    public static func validPost(_ id: String) -> String? { Sanitize.fullname(id, kind: "t3_") }

    private static func prefixed(_ id: String, kind: String) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix(kind) {
            return kind + trimmed.dropFirst(kind.count)
        }
        return kind + trimmed
    }
}
