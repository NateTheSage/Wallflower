//
//  SavedPostsListView.swift
//  Wallflower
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
        PostsListView(header: { missingCopiesNote },
                      posts: library.savedPosts,
                      displayMode: $displayMode,
                      hasMore: false,
                      emptyMessage: library.savedPostsWithoutCopy.isEmpty
                        ? "Posts you save are downloaded and listed here, so you can read them offline. Use Save Offline on a post."
                        : "") {
            // Everything saved is already loaded.
        }
        .navigationTitle("Saved offline")
 
    }
}

extension SavedPostsListView {
    /// Saved posts brought in from an import have no offline copy until they're downloaded.
    @ViewBuilder
    private var missingCopiesNote: some View {
        let missing = library.savedPostsWithoutCopy.count
        if missing > 0 {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle")
                if library.isDownloadingMissing {
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(width: 16, height: 16)
                    Text("Downloading saved posts…")
                } else {
                    Text(missing == 1
                         ? "1 saved post hasn't been downloaded yet."
                         : "\(missing) saved posts haven't been downloaded yet.")
                    Button("Download") {
                        library.downloadMissingSavedPosts()
                    }
                    .help("Downloads them one at a time, at the app's usual pace")
                }
            }
            .padding(.bottom, 8)
        }
    }
}

struct SavedPostListView_Previews: PreviewProvider {
    static var previews: some View {
        SavedPostsListView()
    }
}
