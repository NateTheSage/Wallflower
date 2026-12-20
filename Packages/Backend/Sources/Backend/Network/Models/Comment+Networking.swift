//
//  File.swift
//  
//
//  Created by Thomas Ricouard on 13/07/2020.
//

import Foundation
import Combine

extension Comment {
    public enum Sort: String, CaseIterable {
        case best = "confidence"
        case top, new, controversial, old, qa
    }
    
    static public func fetch(subreddit: String, id: String, sort: Sort = .top) -> AnyPublisher<[ListingResponse<Comment>], Never> {
        let params: [String: String] = ["sort": sort.rawValue]
        return API.shared.request(endpoint: .comments(name: subreddit, id: id), params: params)
            .subscribe(on: DispatchQueue.global())
            .catch { Just([ListingResponse(error: $0.userMessage)]) }
            .eraseToAnyPublisher()
    }
}
