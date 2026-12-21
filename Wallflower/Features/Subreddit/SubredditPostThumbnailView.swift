//
//  SubredditPostThubnailView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 21/07/2020.
//

import SwiftUI
import Backend
import Kingfisher

struct SubredditPostThumbnailView: View {
    @ObservedObject var viewModel: PostViewModel
    @ObservedObject private var library = LocalLibrary.shared
    @AppStorage(SettingsKey.link_previews_enabled) private var linkPreviews = false
    
    /// Reddit's own thumbnail, or (with link previews on) the thumbnail of an embedded video,
    /// which comes from the site it's embedded from.
    private var thumbnail: URL? {
        if let url = post.thumbnailURL, RedditClient.isRedditMediaURL(url) {
            return url
        }
        if linkPreviews {
            return post.thumbnailURL ?? post.secureMedia?.oembed?.thumbnailUrlAsURL
        }
        return nil
    }
    
    private var post: SubredditPost {
        viewModel.post
    }
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            if let url = thumbnail {
                KFImage(url)
                    .frame(width: 80, height: 60)
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(8)
            } else {
                ZStack(alignment: .center) {
                    RoundedRectangle(cornerRadius: 8)
                        .frame(width: 80, height: 60)
                        .foregroundColor(.redditGray)
                    if post.url != nil {
                        if post.selftext == nil || post.selftext?.isEmpty == true {
                            Image(systemName: "link")
                                .imageScale(.large)
                                .foregroundColor(.gray)
                        } else {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .imageScale(.large)
                                .foregroundColor(.gray)
                        }
                    }
                }
            }
            if library.isSaved(post) {
                Image(systemName: "bookmark.fill")
                    .imageScale(.medium)
                    .foregroundColor(.accentColor)
                    .padding(.leading, 6)
                    .padding(.top, -2)
                    .transition(.move(edge: .top))
                    .animation(.interactiveSpring(), value: library.isSaved(post))
            }
        }.padding(4)
    }
}

struct SubredditPostThubnailView_Previews: PreviewProvider {
    static var previews: some View {
        SubredditPostThumbnailView(viewModel: PostViewModel(post: static_listing))
    }
}
