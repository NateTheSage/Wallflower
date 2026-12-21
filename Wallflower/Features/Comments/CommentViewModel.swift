//
//  CommentViewModel.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 12/08/2020.
//

import Foundation
import SwiftUI
import Combine
import Backend

class CommentViewModel: ObservableObject {
    @Published var comment: Comment
    
    private var cancellableStore: [AnyCancellable] = []
    
    init(comment: Comment) {
        self.comment = comment
    }
    
    /// Bookmarks the comment on this Mac, or removes the bookmark.
    func toggleSave() {
        LocalLibrary.shared.toggleSave(comment)
    }
    
}
