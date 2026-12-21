//
//  FeedView.swift
//  Wallflower
//
//  A feed built from several subreddits: the home feed from your subscriptions, or a group.
//

import SwiftUI
import Combine
import Backend

final class FeedViewModel: ObservableObject {
    @Published private(set) var posts: [SubredditPost]?
    /// Why the feed couldn't be loaded.
    @Published private(set) var errorMessage: String?
    /// Set when some subreddits loaded and others didn't.
    @Published private(set) var note: String?
    @Published private(set) var hasMore = true
    @Published var sort: FeedPlan.Sort {
        didSet {
            UserDefaults.standard.set(sort.rawValue, forKey: SettingsKey.feed_sort_order)
            reload()
        }
    }

    private var subreddits: [String] = []
    private var cursors: [String: String]?
    private var request: AnyCancellable?

    init() {
        sort = FeedPlan.Sort(rawValue: UserDefaults.standard.string(forKey: SettingsKey.feed_sort_order) ?? "") ?? .hot
    }

    /// Shows the feed for `subreddits`, reloading only if the list changed.
    func show(_ subreddits: [String]) {
        let normalized = subreddits.map { $0.lowercased() }.sorted()
        guard normalized != self.subreddits.map({ $0.lowercased() }).sorted() || posts == nil else { return }
        self.subreddits = subreddits
        reload()
    }

    func reload() {
        request?.cancel()
        request = nil
        posts = nil
        cursors = nil
        note = nil
        hasMore = true
        fetch()
    }

    /// The next page; also Try Again after an error.
    func nextPage() {
        guard request == nil else { return }
        fetch()
    }

    private func fetch() {
        errorMessage = nil
        guard !subreddits.isEmpty else {
            posts = []
            hasMore = false
            return
        }
        request = SubredditPost.fetchFeed(subreddits: subreddits, sort: sort, cursors: cursors)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] page in
                guard let self = self else { return }
                self.request = nil
                if let message = page.errorMessage {
                    // Keep the cursors, so Try Again asks for the same page.
                    self.errorMessage = message
                    return
                }
                var seen = Set((self.posts ?? []).map(\.id))
                let fresh = page.posts.filter { seen.insert($0.id).inserted }
                self.posts = (self.posts ?? []) + fresh
                self.cursors = page.cursors
                self.hasMore = page.hasMore
                if page.failedListings > 0 {
                    self.note = "Some of these subreddits couldn't be loaded (they may be private or banned), so their posts are missing."
                } else {
                    self.note = nil
                }
            }
    }
}

struct FeedView: View {
    let title: String
    let subreddits: [String]
    let emptyMessage: String

    @StateObject private var viewModel = FeedViewModel()
    @AppStorage(SettingsKey.subreddit_display_mode) private var displayMode = SubredditPostRow.DisplayMode.large

    var body: some View {
        PostsListView(header: {
            if let note = viewModel.note {
                Label(note, systemImage: "exclamationmark.triangle")
                    .foregroundColor(.secondary)
                    .padding(.bottom, 8)
            }
        },
        posts: viewModel.posts,
        displayMode: .constant(displayMode),
        errorMessage: viewModel.errorMessage,
        hasMore: viewModel.hasMore,
        emptyMessage: emptyMessage) {
            if viewModel.posts == nil {
                viewModel.reload()
            } else {
                viewModel.nextPage()
            }
        }
        .toolbar {
            ToolbarItem {
                Picker("Display layout", selection: $displayMode) {
                    ForEach(SubredditPostRow.DisplayMode.allCases, id: \.self) { item in
                        Image(systemName: item.symbol())
                            .tag(item)
                    }
                }
                .pickerStyle(InlinePickerStyle())
                .help("Select display layout style")
            }

            ToolbarItem {
                Picker(selection: $viewModel.sort, label: Text("Sorting")) {
                    ForEach(FeedPlan.Sort.allCases, id: \.self) { sort in
                        Text(sort.rawValue.capitalized).tag(sort)
                    }
                }
            }

            ToolbarItem {
                Button(action: viewModel.reload) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Reload")
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(subreddits.count == 1 ? "1 subreddit" : "\(subreddits.count) subreddits")
        .frame(minHeight: 500)
        .onAppear {
            viewModel.show(subreddits)
        }
        .onChange(of: subreddits) { newValue in
            viewModel.show(newValue)
        }
    }
}
