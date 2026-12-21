//
//  CommentActionsView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 12/08/2020.
//

import SwiftUI
import Backend

struct CommentActionsView: View {
    @ObservedObject var viewModel: CommentViewModel
    @ObservedObject private var library = LocalLibrary.shared
    @State private var showPicker = false
    
    var body: some View {
        HStack(spacing: 16) {
            Button(action: {
                showPicker.toggle()
            }, label: {
                Label("Share", systemImage: "square.and.arrow.up")
            })
            .buttonStyle(BorderlessButtonStyle())
            .background(SharingsPicker(isPresented: $showPicker,
                                       sharingItems: [viewModel.comment.permalinkURL ?? ""]))
            
            Button(action: {
                viewModel.toggleSave()
            }, label: {
                Label(library.isSaved(viewModel.comment) ? "Saved" : "Save",
                      systemImage: library.isSaved(viewModel.comment) ? "bookmark.fill" : "bookmark")
            })
            .buttonStyle(BorderlessButtonStyle())
            .help("Bookmark this comment on this Mac")
        }
    }
}

struct CommentActionsView_Previews: PreviewProvider {
    static var previews: some View {
        CommentActionsView(viewModel: CommentViewModel(comment: static_comment))
    }
}
