//
//  PostVoteView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 09/07/2020.
//

import SwiftUI
import Backend

/// The post's score. Voting needs a Reddit account, so there are no vote buttons.
struct PostVoteView: View {
    @ObservedObject var viewModel: PostViewModel
    
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: "arrow.up")
                .imageScale(.small)
                .foregroundColor(.gray)
            Text(viewModel.post.ups.toRoundedSuffixAsString())
                .fontWeight(.bold)
                .minimumScaleFactor(0.1)
                .lineLimit(1)
                .help("Score")
        }
        .frame(width: 40)
        .padding(4)
    }
}

struct ListingVoteView_Previews: PreviewProvider {
    static var previews: some View {
        PostVoteView(viewModel: PostViewModel(post: static_listing))
    }
}
