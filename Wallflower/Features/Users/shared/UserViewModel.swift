//
//  UserViewModel.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 26/07/2020.
//

import Foundation
import Backend
import Combine
import SwiftUI

class UserViewModel: ObservableObject {
    let username: String
    
    @Published var user: User?
    @Published public private(set) var overview: [GenericListingContent]?
    @Published public private(set) var submittedPosts: [SubredditPost]?
    @Published public private(set) var comments: [Comment]?
    /// Why the profile or its posts couldn't be loaded (deleted or suspended accounts, a
    /// blocked network…).
    @Published public private(set) var errorMessage: String?
    
    private var cancellable: AnyCancellable?
    private var disposables: [AnyCancellable?] = []
    private var afterOverview: String?
    
    init(username: String) {
        self.username = username
        fetchUser()
    }
    
    init(user: User) {
        self.username = user.name
        self.user = user
        
        fetchOverview()
        fetchSubmitted(after: nil)
        fetchComment(after: nil)
    }
    
    func fetchUser() {
        errorMessage = nil
        cancellable = User.fetchUserAbout(username: username)?
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { [weak self] completion in
                if case let .failure(error) = completion {
                    self?.errorMessage = error.userMessage
                }
            }, receiveValue: { [weak self] data in
                guard let self = self else { return }
                self.user = data.data
                // Opened by name: the posts and comments can load now the account is known.
                if self.overview == nil { self.fetchOverview() }
                if self.submittedPosts == nil { self.fetchSubmitted(after: nil) }
                if self.comments == nil { self.fetchComment(after: nil) }
            })
    }
    
    func fetchOverview() {
        errorMessage = nil
        let cancellable = user?.fetchOverview(after: afterOverview)
            .receive(on: DispatchQueue.main)
            .sink{ content in
                if content.data == nil, let message = content.errorMessage {
                    self.errorMessage = message
                }
                self.afterOverview = content.data?.after
                let listings = content.data?.children.map{ $0.data }
                if self.overview?.last != nil, let listings = listings {
                    self.overview?.append(contentsOf: listings)
                } else if self.overview == nil {
                    self.overview = listings
                }
            }
        disposables.append(cancellable)
    }
    
    public func fetchSubmitted(after: SubredditPost?) {
        let cancellable = user?.fetchSubmitted(after: after)
            .receive(on: DispatchQueue.main)
            .map{ $0.data?.children.map{ $0.data }}
            .sink{ listings in
                if self.submittedPosts?.last != nil, let listings = listings {
                    self.submittedPosts?.append(contentsOf: listings)
                } else if self.submittedPosts == nil {
                    self.submittedPosts = listings
                }
            }
        disposables.append(cancellable)
    }
    
    public func fetchComment(after: Comment?) {
        let cancellable = user?.fetchComments(after: after)
            .receive(on: DispatchQueue.main)
            .map{ $0.data?.children.map{ $0.data }}
            .sink{ listings in
                if self.comments?.last != nil, let listings = listings {
                    self.comments?.append(contentsOf: listings)
                } else if self.comments == nil {
                    self.comments = listings
                }
            }
        disposables.append(cancellable)
    }
}
