import Foundation

/// Why Reddit did not hand back the content that was asked for.
public enum RedditClientError: Error, Equatable, Sendable {
    /// Reddit's "You've been blocked by network security" page. Retrying does not help;
    /// it depends on the network the request comes from.
    case blocked
    /// Reddit redirected the request to its login page, so this content is not
    /// available to logged-out visitors from this network.
    case loginRequired
    /// Too many requests. `retryAfter` is in seconds when Reddit said how long to wait.
    case rateLimited(retryAfter: TimeInterval?)
    /// The content exists but is closed to logged-out visitors, for example a private,
    /// quarantined or banned subreddit. `reason` is Reddit's own word for it when given.
    case forbidden(reason: String?)
    case notFound
    case httpStatus(Int)
    case invalidResponse
    case transport(String)
}

extension RedditClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .blocked:
            return "Reddit is blocking requests from this network."
        case .loginRequired:
            return "Reddit asked for a login before showing this from this network."
        case let .rateLimited(retryAfter):
            if let retryAfter = retryAfter {
                return "Reddit is limiting requests. Try again in \(Int(retryAfter.rounded(.up))) seconds."
            }
            return "Reddit is limiting requests. Try again shortly."
        case let .forbidden(reason):
            if let reason = reason {
                return "This content is not available to logged-out visitors (\(reason))."
            }
            return "This content is not available to logged-out visitors."
        case .notFound:
            return "Not found."
        case let .httpStatus(code):
            return "Reddit answered with HTTP \(code)."
        case .invalidResponse:
            return "Reddit sent a response that could not be read."
        case let .transport(message):
            return message
        }
    }
}
