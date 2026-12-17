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
