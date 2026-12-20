import Foundation
import Combine

extension Subreddit {
    static public func fetchAbout(name: String) -> AnyPublisher<ListingHolder<Subreddit>?, Never> {
        API.shared.request(endpoint: .subredditAbout(name: name))
            .subscribe(on: DispatchQueue.global())
            .replaceError(with: nil)
            .eraseToAnyPublisher()
    }
    
    /// Searches subreddit names and descriptions, the way reddit.com's search page does.
    /// NSFW subreddits are left out unless `includeNSFW` is set.
    static public func search(query: String,
                              includeNSFW: Bool = false,
                              limit: Int = 10) -> AnyPublisher<ListingResponse<Subreddit>, Never> {
        var params = ["q": query, "limit": String(limit)]
        if includeNSFW {
            params["include_over_18"] = "on"
        }
        return API.shared.request(endpoint: .searchSubreddit, params: params)
            .subscribe(on: DispatchQueue.global())
            .catch { Just(ListingResponse(error: $0.userMessage)) }
            .eraseToAnyPublisher()
    }
}
