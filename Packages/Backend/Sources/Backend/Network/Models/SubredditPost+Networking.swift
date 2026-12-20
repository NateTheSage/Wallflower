//
//  File.swift
//  
//
//  Created by Thomas Ricouard on 21/07/2020.
//

import Foundation
import Combine
import RedditLibrary

extension SubredditPost {    
    static public func fetch(subreddit: String,
                             sort: String,
                             after: String?) -> AnyPublisher<ListingResponse<SubredditPost>, Never> {
        var params: [String: String] = [:]
        if let listing = after {
            params["after"] = "t3_\(listing)"
        }
        return API.shared.request(endpoint: .subreddit(name: subreddit, sort: sort),
                                  params: params)
            .subscribe(on: DispatchQueue.global())
            .catch { Just(ListingResponse(error: $0.userMessage)) }
            .eraseToAnyPublisher()
    }
    
    /// Loads one post by id, for opening it from history or a saved comment.
    static public func fetch(id: String) -> AnyPublisher<ListingResponse<SubredditPost>, Never> {
        guard let fullname = RedditFullname.validPost(id) else {
            return Just(ListingResponse(error: "That isn't a Reddit post id.")).eraseToAnyPublisher()
        }
        return API.shared.request(endpoint: .postByID(fullname: fullname))
            .subscribe(on: DispatchQueue.global())
            .catch { Just(ListingResponse(error: $0.userMessage)) }
            .eraseToAnyPublisher()
    }
}
