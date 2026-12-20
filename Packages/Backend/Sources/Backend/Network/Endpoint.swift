import Foundation

public enum Endpoint {
    case subreddit(name: String, sort: String?)
    case subredditAbout(name: String)
    case searchSubreddit
    case search
    case searchPosts(name: String)
    case comments(name: String, id: String)
    case userAbout(username: String)
    case userOverview(usernmame: String)
    case userSubmitted(username: String)
    case userComments(username: String)
    case trendingSubreddits
    /// A combined listing such as `r/swift+iosprogramming/hot`, as built by `FeedPlan`.
    case combinedFeed(path: String)
    /// One post by its fullname (`t3_<id>`), wherever it was posted.
    case postByID(fullname: String)
    
    func path() -> String {
        switch self {
        case let .subreddit(name, sort):
            if name == "top" || name == "best" || name == "new" || name == "rising" || name == "hot" {
                return name
            } else if let sort = sort {
                return "r/\(name)/\(sort)"
            } else {
                return "r/\(name)"
            }
        case .searchSubreddit:
            return "subreddits/search"
        case let .comments(name, id):
            return "r/\(name)/comments/\(id)"
        case let .subredditAbout(name):
            return "r/\(name)/about"
        case let .userAbout(username):
            return "user/\(username)/about"
        case let .userOverview(username):
            return "user/\(username)/overview"
        case let .userSubmitted(username):
            return "user/\(username)/submitted"
        case let .userComments(username):
            return "user/\(username)/comments"
        case let .combinedFeed(path):
            return path
        case let .postByID(fullname):
            return "by_id/\(fullname)"
        case .trendingSubreddits:
            return "api/trending_subreddits"
        case .search:
            return "search"
        case let .searchPosts(name):
            return "r/\(name)/search"
        }
    }
}
