//
//  File.swift
//  
//
//  Created by Thomas Ricouard on 09/07/2020.
//

import Foundation
import RedditClient

public enum NetworkError: Error {
    case unknown(data: Data)
    case message(reason: String, data: Data)
    case parseError(reason: Error)
    case redditAPIError(error: RedditError, data: Data)
    /// Reddit refused or failed the request: blocked network, rate limit, private content and so on.
    case client(RedditClientError)
    /// The request would change something on Reddit, which browsing without an account cannot do.
    case readOnly
}

extension NetworkError {
    /// A sentence to show in place of content that couldn't be loaded.
    public var userMessage: String {
        switch self {
        case let .client(error):
            return error.localizedDescription
        case .readOnly:
            return "That isn't available without a Reddit account."
        case .parseError:
            return "Reddit sent a reply this version of the app can't read."
        case let .redditAPIError(error, _):
            return error.message ?? "Reddit returned an error."
        case let .message(reason, _):
            return reason
        case .unknown:
            return "Something went wrong loading this. Try again in a moment."
        }
    }
}
