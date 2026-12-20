import Foundation
import Combine
import RedditLibrary

/// One page of a feed built from several subreddits (the home feed, or a group).
public struct FeedPage {
    public var posts: [SubredditPost]
    /// Where to continue each combined listing; a listing that has run out is left out.
    public var cursors: [String: String]
    /// Set when no listing could be loaded at all.
    public var errorMessage: String?
    /// How many of the listings failed while others worked.
    public var failedListings: Int

    public var hasMore: Bool { !cursors.isEmpty }
}

extension SubredditPost {
    /// Loads a feed of `subreddits` without an account, using Reddit's combined listings
    /// (`r/a+b+c/hot`), split by `FeedPlan` when the list is long.
    ///
    /// Pass nil for `cursors` to load the first page, or the previous page's `cursors` for the
    /// next one.
    static public func fetchFeed(subreddits: [String],
                                 sort: FeedPlan.Sort,
                                 cursors: [String: String]?) -> AnyPublisher<FeedPage, Never> {
        let allPaths = FeedPlan.paths(for: subreddits, sort: sort)
        let paths = cursors.map { cursors in allPaths.filter { cursors[$0] != nil } } ?? allPaths
        guard !paths.isEmpty else {
            return Just(FeedPage(posts: [], cursors: [:], errorMessage: nil, failedListings: 0))
                .eraseToAnyPublisher()
        }
        let requests = paths.enumerated().map { index, path -> AnyPublisher<(Int, String, ListingResponse<SubredditPost>), Never> in
            var params = ["limit": "50"]
            if let after = cursors?[path] {
                params["after"] = after
            }
            return API.shared.request(endpoint: .combinedFeed(path: path), params: params)
                .catch { Just(ListingResponse(error: $0.userMessage)) }
                .map { (index, path, $0) }
                .eraseToAnyPublisher()
        }
        // All listings at once (the client spaces the requests out); flatMap rather than
        // MergeMany so this also builds against OpenCombine for the Linux checks.
        return Publishers.Sequence<[AnyPublisher<(Int, String, ListingResponse<SubredditPost>), Never>], Never>(sequence: requests)
            .flatMap { $0 }
            .collect()
            .map { results in
                let ordered = results.sorted { $0.0 < $1.0 }
                var next: [String: String] = [:]
                var pages: [[SubredditPost]] = []
                var firstError: String?
                var failed = 0
                for (_, path, response) in ordered {
                    guard let data = response.data else {
                        failed += 1
                        firstError = firstError ?? response.errorMessage
                        // Try this listing again with the next page.
                        if let cursor = cursors?[path] {
                            next[path] = cursor
                        }
                        continue
                    }
                    let posts = data.children.map(\.data)
                    pages.append(posts)
                    if let after = data.after, !posts.isEmpty {
                        next[path] = after
                    }
                }
                let merged = FeedPlan.merge(pages, sort: sort, id: \.id, created: \.createdUtc)
                let allFailed = failed == ordered.count
                return FeedPage(posts: merged,
                                cursors: next,
                                errorMessage: allFailed ? (firstError ?? "The feed couldn't be loaded.") : nil,
                                failedListings: allFailed ? 0 : failed)
            }
            .eraseToAnyPublisher()
    }
}
