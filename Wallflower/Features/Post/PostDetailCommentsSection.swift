//
//  PostDetailCommentsSection.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 10/07/2020.
//

import SwiftUI
import Backend
import UI

struct PostDetailCommentsSection: View {
    @ObservedObject var viewModel: PostViewModel
    private let placeholderComments = Array(repeating: static_comment, count: 10)
    
    var body: some View {
        Divider()
        
        Picker("Sort by", selection: $viewModel.commentsSort) {
            ForEach(Comment.Sort.allCases, id: \.self) { sort in
                Text(sort.label()).tag(sort)
            }
        }
        .pickerStyle(MenuPickerStyle())
        .frame(width: 170)
        .padding(.bottom, 8)
        
        if viewModel.showingSavedComments {
            Label("Reddit couldn't be reached, so these are the comments from your saved copy.",
                  systemImage: "arrow.down.circle")
                .foregroundColor(.secondary)
        }
        if let message = viewModel.commentsError {
            ErrorRow(message: message, retry: viewModel.fechComments)
        } else if viewModel.comments?.isEmpty == true {
            Text("No comments yet.")
                .foregroundColor(.secondary)
        }
        
        RecursiveView(data: viewModel.comments ?? placeholderComments,
                      children: \.repliesComments) { comment in
            CommentRow(comment: comment,
                       isRoot: comment.parentId == "t3_" + viewModel.post.id || viewModel.comments == nil)
                .redacted(reason: viewModel.comments == nil ? .placeholder : [])
        }
    }
}
