//
//  LibraryScreens.swift
//  Wallflower
//
//  Screens for what's kept on this Mac: reading history and saved comments, plus a view that
//  opens a post from its id.
//

import SwiftUI
import Combine
import Backend

/// Loads a post by id: from its saved copy if there is one, otherwise from Reddit.
final class PostLoader: ObservableObject {
    @Published private(set) var viewModel: PostViewModel?
    @Published private(set) var errorMessage: String?
    private let postID: String
    private var request: AnyCancellable?

    init(postID: String) {
        self.postID = postID
    }

    func load() {
        guard viewModel == nil, request == nil else { return }
        if let saved = LocalLibrary.shared.archivedPost(postID) {
            viewModel = PostViewModel(post: saved)
            return
        }
        errorMessage = nil
        request = SubredditPost.fetch(id: postID)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] response in
                guard let self = self else { return }
                self.request = nil
                if let post = response.data?.children.first?.data {
                    self.viewModel = PostViewModel(post: post)
                } else {
                    self.errorMessage = response.errorMessage ?? "Reddit doesn't have this post any more."
                }
            }
    }
}

struct PostLoaderView: View {
    @StateObject private var loader: PostLoader

    init(postID: String) {
        _loader = StateObject(wrappedValue: PostLoader(postID: postID))
    }

    var body: some View {
        Group {
            if let viewModel = loader.viewModel {
                PostDetailView(viewModel: viewModel)
            } else if let message = loader.errorMessage {
                List {
                    ErrorRow(message: message, retry: loader.load)
                }
            } else {
                LoadingRow(text: "Loading post")
            }
        }
        .onAppear(perform: loader.load)
    }
}

// MARK: - History

struct HistoryView: View {
    @ObservedObject private var library = LocalLibrary.shared
    @State private var isConfirmingClear = false

    var body: some View {
        List {
            if !library.isHistoryEnabled {
                Label("History is paused: posts you open aren't being added.",
                      systemImage: "pause.circle")
                    .foregroundColor(.secondary)
            }
            if library.history.isEmpty {
                Text("Posts you open will be listed here. History stays on this Mac.")
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            }
            ForEach(library.history) { entry in
                NavigationLink(destination: PostLoaderView(postID: entry.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title ?? "Untitled post")
                            .fontWeight(.bold)
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            if let subreddit = entry.subreddit {
                                Text("r/\(subreddit)")
                            }
                            Text(entry.visitedAt, style: .relative) + Text(" ago")
                        }
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .contextMenu {
                    Button("Remove from History") {
                        library.removeFromHistory(entry.id)
                    }
                    if let url = entry.redditURL {
                        Button("Open in Browser") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .frame(minWidth: 400, idealWidth: 500, maxWidth: 700)
        .navigationTitle("History")
        .toolbar {
            ToolbarItem {
                Button(library.isHistoryEnabled ? "Pause History" : "Resume History") {
                    library.setHistoryEnabled(!library.isHistoryEnabled)
                }
            }
            ToolbarItem {
                Button("Clear History…") {
                    isConfirmingClear = true
                }
                .disabled(library.history.isEmpty)
            }
        }
        .alert(isPresented: $isConfirmingClear) {
            Alert(title: Text("Clear your reading history?"),
                  message: Text("This removes every post from History and un-greys posts you've read. It can't be undone."),
                  primaryButton: .destructive(Text("Clear History"), action: library.clearHistory),
                  secondaryButton: .cancel())
        }
    }
}

// MARK: - Saved comments

struct SavedCommentsView: View {
    @ObservedObject private var library = LocalLibrary.shared

    var body: some View {
        List {
            if library.savedComments.isEmpty {
                Text("Comments you save are listed here. Use Save under a comment.")
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            }
            ForEach(library.savedComments) { comment in
                row(for: comment)
                    .contextMenu {
                        Button("Remove") {
                            library.unsave(comment: comment.id)
                        }
                        if let url = comment.redditURL {
                            Button("Open in Browser") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
            }
        }
        .listStyle(.inset)
        .frame(minWidth: 400, idealWidth: 500, maxWidth: 700)
        .navigationTitle("Saved Comments")
    }

    @ViewBuilder
    private func row(for comment: SavedComment) -> some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let author = comment.author {
                    Text("u/\(author)").fontWeight(.bold)
                }
                if let subreddit = comment.subreddit {
                    Text("in r/\(subreddit)").foregroundColor(.secondary)
                }
            }
            .font(.footnote)
            if let title = comment.postTitle {
                Text(title)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Text(comment.body ?? "This comment was saved from a data export without its text.")
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)

        if let postID = Self.postID(inPermalink: comment.permalink) {
            NavigationLink(destination: PostLoaderView(postID: postID)) { content }
        } else {
            content
        }
    }

    /// The post id in a comment's permalink, `/r/<sub>/comments/<post id>/<slug>/<comment id>/`.
    static func postID(inPermalink permalink: String?) -> String? {
        guard let parts = permalink?.split(separator: "/"),
              let index = parts.firstIndex(of: "comments"),
              index + 1 < parts.count else { return nil }
        return String(parts[index + 1])
    }
}
