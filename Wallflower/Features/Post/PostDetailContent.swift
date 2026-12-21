//
//  PostDetailContent.swift
//  Wallflower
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
    @State private var loadExternalImage = false
    
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp"]
    
    /// Reddit's own images, saved copies, and (with link previews on, or after a click) images
    /// on other sites.
    private func isLoadAllowed(_ url: URL) -> Bool {
        RedditClient.isRedditMediaURL(url)
            || LocalLibrary.shared.localImage(for: url, postID: listing.id) != nil
            || linkPreviews
            || loadExternalImage
    }
    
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
            Markdown(Document(LinkSafety.markdownWithoutImages(text)))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let video = listing.secureMedia?.video, video.isRedditVideo {
            HStack {
                Spacer()
                RedditVideoPlayer(video: video, postID: listing.id)
                    .frame(width: min(500, CGFloat(video.width)),
                           height: min(500, CGFloat(video.height)))
                Spacer()
            }
        } else if let url = listing.url, let realURL = URL(string: url) {
            if Self.imageExtensions.contains(realURL.pathExtension.lowercased()) {
                HStack {
                    Spacer()
                    if isLoadAllowed(realURL) {
                        image(for: realURL)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .background(Color.gray)
                            .frame(maxHeight: 400)
                            .padding()
                    } else {
                        // Images on other sites load only when asked, like link previews.
                        Button {
                            loadExternalImage = true
                        } label: {
                            Label("Show image from \(realURL.host ?? "another site")", systemImage: "photo")
                        }
                        .help("Loading it shows that site your IP address. Turn on link previews in Settings to load these automatically.")
                        .padding()
                    }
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

/// Plays a Reddit video: the saved copy (with its separately saved sound) when the post was
/// saved, otherwise Reddit's stream. The player is made once, not on every redraw.
private struct RedditVideoPlayer: View {
    @StateObject private var holder: PlayerHolder
    
    init(video: Video, postID: String) {
        _holder = StateObject(wrappedValue: PlayerHolder(video: video, postID: postID))
    }
    
    var body: some View {
        VideoPlayer(player: holder.player)
            .onDisappear { holder.player.pause() }
    }
    
    final class PlayerHolder: ObservableObject {
        let player: AVPlayer
        
        init(video: Video, postID: String) {
            if let saved = LocalLibrary.shared.localVideo(for: video.url, postID: postID) {
                player = AVPlayer(playerItem: Self.item(video: saved.video, audio: saved.audio))
            } else {
                player = AVPlayer(url: video.streamURL ?? video.url)
            }
        }
        
        /// Puts the saved video and sound files together, or plays the video alone.
        private static func item(video: URL, audio: URL?) -> AVPlayerItem {
            guard let audio = audio else { return AVPlayerItem(url: video) }
            let composition = AVMutableComposition()
            let videoAsset = AVURLAsset(url: video)
            let audioAsset = AVURLAsset(url: audio)
            guard let videoTrack = videoAsset.tracks(withMediaType: .video).first,
                  let audioTrack = audioAsset.tracks(withMediaType: .audio).first,
                  let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                return AVPlayerItem(url: video)
            }
            let range = CMTimeRange(start: .zero, duration: videoAsset.duration)
            do {
                try compositionVideo.insertTimeRange(range, of: videoTrack, at: .zero)
                let audioRange = CMTimeRange(start: .zero, duration: min(audioAsset.duration, videoAsset.duration))
                try compositionAudio.insertTimeRange(audioRange, of: audioTrack, at: .zero)
                compositionVideo.preferredTransform = videoTrack.preferredTransform
            } catch {
                return AVPlayerItem(url: video)
            }
            return AVPlayerItem(asset: composition)
        }
    }
}

struct PostDetailContent_Previews: PreviewProvider {
    static var previews: some View {
        PostDetailContent(listing: static_listing, redrawLink: .constant(false))
    }
}
