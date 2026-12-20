//
//  PostDetailContent.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 10/07/2020.
//

import SwiftUI
import Backend
import AVKit
import Kingfisher
import MarkdownUI

struct PostDetailContent: View {
    let listing: SubredditPost
    @Binding var redrawLink: Bool
    @AppStorage(SettingsKey.link_previews_enabled) private var linkPreviews = false
    
    /// Uses the saved copy of the image when the post was saved offline.
    private func image(for url: URL) -> KFImage {
        if let local = LocalLibrary.shared.localImage(for: url, postID: listing.id) {
            return KFImage(source: .provider(LocalFileImageDataProvider(fileURL: local)))
        }
        return KFImage(url)
    }
    
    @ViewBuilder
    var body: some View {
        if let text = listing.selftext ?? listing.description {
            Markdown(Document(text))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let video = listing.secureMedia?.video {
            HStack {
                Spacer()
                VideoPlayer(player: AVPlayer(url: video.url))
                    .frame(width: min(500, CGFloat(video.width)),
                           height: min(500, CGFloat(video.height)))
                Spacer()
            }
        } else if let url = listing.url, let realURL = URL(string: url) {
            if realURL.pathExtension == "jpg" || realURL.pathExtension == "png" {
                HStack {
                    Spacer()
                    image(for: realURL)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .background(Color.gray)
                        .frame(maxHeight: 400)
                        .padding()
                    Spacer()
                }
            } else if (listing.selftext == nil || listing.selftext?.isEmpty == true),
                      realURL.scheme == "https" || realURL.scheme == "http" {
                if linkPreviews {
                    LinkPresentationView(url: realURL, redraw: $redrawLink)
                } else {
                    // Without a preview nothing is fetched until the person clicks.
                    Link(destination: realURL) {
                        Label(realURL.host ?? realURL.absoluteString, systemImage: "link")
                    }
                }
            }
        }
    }
}

struct PostDetailContent_Previews: PreviewProvider {
    static var previews: some View {
        PostDetailContent(listing: static_listing, redrawLink: .constant(false))
    }
}
