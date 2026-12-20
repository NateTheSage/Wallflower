//
//  SavedPostsListView.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 24/07/2020.
//

import SwiftUI
import Backend

struct SavedPostsListView: View {
    @ObservedObject private var library = LocalLibrary.shared
    @State private var displayMode = SubredditPostRow.DisplayMode.large
    
    /// Posts saved on this Mac, newest first. They open from the saved copy when Reddit can't be reached.
    var body: some View {
        PostsListView(header: { EmptyView() },
                      posts: library.savedPosts,
                      displayMode: $displayMode) {
            // Everything saved is already loaded.
        }
        .navigationTitle("Saved offline")
 
    }
}

struct SavedPostListView_Previews: PreviewProvider {
    static var previews: some View {
        SavedPostsListView()
    }
}
