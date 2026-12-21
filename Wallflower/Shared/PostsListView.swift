//
//  PostsListView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 25/07/2020.
//

import SwiftUI
import Backend

struct PostsListView<Header: View>: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.posts?.count == rhs.posts?.count &&
            rhs.displayMode == lhs.displayMode &&
            lhs.errorMessage == rhs.errorMessage &&
            lhs.hasMore == rhs.hasMore
    }
    
    private let loadingPlaceholders = Array(repeating: static_listing, count: 10)
    
    @ViewBuilder var header: () -> Header
    let posts: [SubredditPost]?
    @Binding var displayMode: SubredditPostRow.DisplayMode
    /// Why the last page couldn't be loaded. Shown with a Try Again button.
    var errorMessage: String? = nil
    /// False once the last page has been loaded.
    var hasMore: Bool = true
    var emptyMessage: String = "No posts here."
    /// Loads the next page, or the first one when `posts` is nil. Also used by Try Again.
    var onNextPage: (() -> Void)
    
    var body: some View {
        List {
            header()
            ForEach(posts ?? (errorMessage == nil ? loadingPlaceholders : [])) { post in
                SubredditPostRow(post: post,
                                 displayMode: $displayMode)
                    .equatable()
                    .redacted(reason: posts == nil ? .placeholder : [])
            }
            if let message = errorMessage {
                ErrorRow(message: message, retry: onNextPage)
            } else if posts?.isEmpty == true {
                Text(emptyMessage)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else if posts != nil && hasMore {
                LoadingRow(text: "Loading next page")
                    .onAppear {
                        self.onNextPage()
                    }
            }
        }
        .listStyle(.inset)
        .frame(minWidth: 400, idealWidth: 500, maxWidth: 700)
    }
}

struct PostsListView_Previews: PreviewProvider {
    static var previews: some View {
        PostsListView(header: { EmptyView() },
                      posts: nil,
                      displayMode: .constant(.large),
                      onNextPage: {
            
        })
    }
}
