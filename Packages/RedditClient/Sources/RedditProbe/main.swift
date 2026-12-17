import Foundation
import RedditClient

// Checks which kinds of logged-out reading Reddit allows from this network, using the same
// client the app uses. Run from Packages/RedditClient with: swift run reddit-probe

let checks: [(label: String, path: String, query: [String: String], json: Bool)] = [
    ("Subreddit listing", "r/swift/hot", ["limit": "2"], true),
    ("Subreddit about", "r/swift/about", [:], true),
    ("Combined feed", "r/swift+iosprogramming/new", ["limit": "2"], true),
    ("Comments", "r/swift/comments/1", ["limit": "1"], true),
    ("Search", "search", ["q": "swiftui", "limit": "2"], true),
    ("User profile", "user/spez/about", [:], true),
    ("Trending", "api/trending_subreddits", [:], true),
    ("Subreddit RSS", "r/swift/.rss", [:], false),
]

let client = RedditClient.shared
print("User-Agent: \(client.configuration.userAgent)\n")

for check in checks {
    let label = check.label.padding(toLength: 18, withPad: " ", startingAt: 0)
    do {
        let data = try await client.get(path: check.path, query: check.query, json: check.json)
        print("OK      \(label) \(data.count) bytes")
    } catch let error as RedditClientError {
        print("FAILED  \(label) \(error) - \(error.localizedDescription)")
    } catch {
        print("FAILED  \(label) \(error)")
    }
}

if let rateLimit = await client.rateLimit {
    print("\nRate limit: \(rateLimit.remaining) left, \(rateLimit.used.map { "\($0)" } ?? "?") used")
} else {
    print("\nReddit sent no rate-limit headers.")
}
