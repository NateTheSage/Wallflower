//
//  PostDetailViewModel.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 10/07/2020.
//

import Foundation
import SwiftUI
import Combine
import Backend

class PostViewModel: ObservableObject {
    @Published var post: SubredditPost
    @Published var comments: [Comment]?
    @AppStorage(SettingsKey.comments_default_sort_order) var commentsSort = Comment.Sort.top {
        didSet {
            fechComments()
        }
    }
    
    private var cancellableStore: [AnyCancellable] = []
    
    init(post: SubredditPost) {
        self.post = post
    }
    
    /// Adds the post to the local reading history.
    func postVisit() {
        LocalLibrary.shared.recordVisit(post)
    }
    
    /// Saves the whole post (with comments and Reddit-hosted images) for reading offline, or
    /// removes the saved copy.
    func toggleSave() {
        LocalLibrary.shared.toggleSave(post, commentSort: commentsSort.rawValue)
    }
    
    /// Loads comments from Reddit. If that fails and the post was saved, shows the saved ones.
    func fechComments() {
        comments = nil
        let postID = post.id
        let cancellable = Comment.fetch(subreddit: post.subreddit, id: post.id, sort: commentsSort)
            .receive(on: DispatchQueue.main)
            .map{ $0.last?.comments }
            .sink{ [weak self] comments in
                if let comments = comments, !comments.isEmpty {
                    self?.comments = comments
                } else {
                    self?.comments = LocalLibrary.shared.archivedComments(postID) ?? comments
                }
            }
        cancellableStore.append(cancellable)
    }
}

extension Comment.Sort {
    public func label() -> String {
        switch self {
        case .best:
            return "Best"
        default:
            return self.rawValue.capitalized
        }
    }
}
