//
//  File.swift
//  
//
//  Created by Thomas Ricouard on 22/07/2020.
//

import Foundation
import Combine
import RedditClient

public struct RedditError: Decodable {
    public let message: String?
    public let error: Int?
    
    static public func processNetworkError(error: NetworkError) -> RedditError {
        switch error {
        case let .redditAPIError(error, _):
            return error
        case .readOnly:
            return RedditError(message: "Not available when browsing without an account", error: 403)
        case let .client(error):
            return RedditError(message: error.localizedDescription, error: nil)
        default:
            return RedditError(message: "Unknown error", error: -999)
        }
    }
}

