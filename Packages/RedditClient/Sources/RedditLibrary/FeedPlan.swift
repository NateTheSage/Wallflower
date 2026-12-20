import Foundation

/// Builds a home feed from local subscriptions without an account, using Reddit's combined
/// feeds: `r/swift+iosprogramming/hot` lists both subreddits together.
public enum FeedPlan {
    public enum Sort: String, Sendable, CaseIterable {
        case hot, new, top, rising
    }

    /// The listing paths to fetch for `subreddits`, for example `r/a+b+c/hot`. Large lists are
    /// split so no single request names more than `maxPerRequest` subreddits or gets too long.
    public static func paths(for subreddits: [String], sort: Sort,
                             maxPerRequest: Int = 50, maxPathLength: Int = 1_500) -> [String] {
        let names = Library.cleanNames(subreddits)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        var chunks: [[String]] = []
        var current: [String] = []
        var length = 0
        for name in names {
            let added = name.count + (current.isEmpty ? 0 : 1)
            if !current.isEmpty && (current.count >= max(1, maxPerRequest) || length + added > maxPathLength) {
                chunks.append(current)
                current = []
                length = 0
            }
            length += name.count + (current.isEmpty ? 0 : 1)
            current.append(name)
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.map { "r/\($0.joined(separator: "+"))/\(sort.rawValue)" }
    }

    /// Joins the pages fetched for `paths(for:sort:)` into one feed, dropping repeats.
    /// Newest-first feeds are sorted by date; the others take turns, so each chunk keeps its
    /// own ranking and no one chunk crowds out the rest.
    public static func merge<Item>(_ pages: [[Item]], sort: Sort,
                                   id: (Item) -> String, created: (Item) -> Date) -> [Item] {
        var seen = Set<String>()
        var merged: [Item] = []
        if sort == .new {
            for item in pages.joined().sorted(by: { created($0) > created($1) }) where seen.insert(id(item)).inserted {
                merged.append(item)
            }
            return merged
        }
        let longest = pages.map(\.count).max() ?? 0
        for index in 0..<longest {
            for page in pages where index < page.count {
                let item = page[index]
                if seen.insert(id(item)).inserted {
                    merged.append(item)
                }
            }
        }
        return merged
    }
}
