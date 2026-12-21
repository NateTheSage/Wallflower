//
//  CommentVoteView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 12/08/2020.
//

import SwiftUI
import Backend

/// The comment's score. Voting needs a Reddit account, so there are no vote buttons.
struct CommentVoteView: View {
    @ObservedObject var viewModel: CommentViewModel
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up")
                .imageScale(.small)
            Text(viewModel.comment.score?.toRoundedSuffixAsString() ?? "–")
                .font(.callout)
                .lineLimit(1)
        }
        .help("Score")
    }
}

struct CommentVoteView_Previews: PreviewProvider {
    static var previews: some View {
        CommentVoteView(viewModel: CommentViewModel(comment: static_comment))
    }
}
