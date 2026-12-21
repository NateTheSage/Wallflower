//
//  PostDetailActions.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 10/07/2020.
//

import SwiftUI
import Backend

struct PostDetailActionsView: View {
    @ObservedObject var viewModel: PostViewModel
    @ObservedObject private var library = LocalLibrary.shared
    @State private var showPicker = false
    
    var body: some View {
        HStack(spacing: 16) {
            Button(action: {
                
            }, label: {
                Label("\(viewModel.post.numComments) comments", systemImage: "bubble.middle.bottom.fill")
                    .foregroundColor(.white)
            }).buttonStyle(BorderlessButtonStyle())
            
            Button(action: {
                showPicker.toggle()
            }, label: {
                Label("Share", systemImage: "square.and.arrow.up")
                    .foregroundColor(.white)
            })
            .buttonStyle(BorderlessButtonStyle())
            .background(SharingsPicker(isPresented: $showPicker,
                                       sharingItems: [viewModel.post.redditURL ?? ""]))
            

            if library.isDownloading(viewModel.post) {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(width: 16, height: 16)
                    Text("Saving…")
                }
            } else {
                let saved = library.isSaved(viewModel.post)
                Button(action: {
                    viewModel.toggleSave()
                }, label: {
                    Label(saved ? "Saved offline" : "Save offline",
                          systemImage: saved ? "arrow.down.circle.fill" : "arrow.down.circle")
                        .foregroundColor(saved ? .accentColor : .white)
                })
                .buttonStyle(BorderlessButtonStyle())
                .help(saved ? "Remove the saved copy" : "Download this post and its comments to read offline")
            }
        }
    }
}

struct PostDetailActions_Previews: PreviewProvider {
    static var previews: some View {
        PostDetailActionsView(viewModel: PostViewModel(post: static_listing))
    }
}
