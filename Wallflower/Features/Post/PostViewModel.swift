//
//  PostDetailViewModel.swift
//  Wallflower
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
    /// Why the comments couldn't be loaded (when there's no saved copy to show instead).
    @Published var commentsError: String?
    /// True when the comments shown come from the saved copy because Reddit couldn't be reached.
    @Published var showingSavedComments = false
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
        commentsError = nil
        showingSavedComments = false
        let postID = post.id
        let cancellable = Comment.fetch(subreddit: post.subreddit, id: post.id, sort: commentsSort)
            .receive(on: DispatchQueue.main)
            .sink{ [weak self] responses in
                guard let self = self else { return }
                let fetched = responses.last?.data != nil ? responses.last?.comments : nil
                if let fetched = fetched, !fetched.isEmpty {
                    self.comments = fetched
                } else if let saved = LocalLibrary.shared.archivedComments(postID), !saved.isEmpty {
                    self.comments = saved
                    self.showingSavedComments = fetched == nil
                } else {
                    self.comments = fetched ?? []
                    if fetched == nil {
                        self.commentsError = responses.last?.errorMessage ?? "Reddit didn't send the comments."
                    }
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
