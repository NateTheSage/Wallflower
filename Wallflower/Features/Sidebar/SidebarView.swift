//
//  Sidebar.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 08/07/2020.
//

import SwiftUI
import Backend
import UI

struct SidebarView: View {
    /// Asks for a name for a new group, which starts with `subreddit` if there is one.
    private struct NewGroupRequest: Identifiable {
        let id = UUID()
        let subreddit: String?
    }

    static let homeFeedTag = "home-feed"

    @EnvironmentObject private var uiState: UIState
    @EnvironmentObject private var localData: LocalDataStore
    @ObservedObject private var library = LocalLibrary.shared

    @State private var isAddPopoverPresented = false
    @State private var newGroupRequest: NewGroupRequest?
    @State private var groupBeingRenamed: SubredditGroup?
    @State private var groupPendingDeletion: SubredditGroup?

    var body: some View {
        List(selection: $uiState.sidebarSelection) {
            mainSection
            librarySection
            groupsSection
            subscriptionSection
            recentlyVisitedSection
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItemGroup {
                Button(action: toggleSidebar, label: {
                    Image(systemName: "sidebar.left")
                })
            }
        }
        .sheet(item: $newGroupRequest) { request in
            GroupNameSheet(title: "New Group", confirmTitle: "Create", name: "") { name in
                library.createGroup(named: name, subreddits: request.subreddit.map { [$0] } ?? [])
            }
        }
        .sheet(item: $groupBeingRenamed) { group in
            GroupNameSheet(title: "Rename Group", confirmTitle: "Rename", name: group.name) { name in
                library.renameGroup(group.id, to: name)
            }
        }
        .alert(item: $groupPendingDeletion) { group in
            Alert(title: Text("Delete “\(group.name)”?"),
                  message: Text("The group is removed. Your subscriptions stay as they are."),
                  primaryButton: .destructive(Text("Delete")) { library.deleteGroup(group.id) },
                  secondaryButton: .cancel())
        }
    }

    // MARK: - Sections

    private var mainSection: some View {
        Section(header: Text(SidebarItem.home.title())) {
            NavigationLink(destination: QuickSearchFullResultsView(),
                           isActive: uiState.isSearchActive,
                           label: {
                            Label("Search", systemImage: "magnifyingglass")
                           })
                .tag(UIState.Constants.searchTag)
            NavigationLink(destination: homeFeed) {
                Label("Home", systemImage: "house")
            }
            .tag(Self.homeFeedTag)
            .help("Posts from your subscriptions")
            ForEach(UIState.DefaultChannels.allCases, id: \.self) { item in
                NavigationLink(destination:
                                SubredditPostsListView(name: item.rawValue)
                                .equatable()) {
                    Label(LocalizedStringKey(item.rawValue.capitalized), systemImage: item.icon())
                }.tag(item.rawValue)
            }
        }
    }

    private var homeFeed: some View {
        FeedView(title: "Home",
                 subreddits: library.subscriptions.map(\.name),
                 emptyMessage: "Home shows posts from the subreddits you subscribe to. Subscriptions are kept on this Mac; no Reddit account is needed. Use the + next to Subscriptions, or browse Hot and subscribe from a subreddit's info button. You can also import your subscriptions from Reddit's data export with File > Import Library.")
    }

    private var librarySection: some View {
        Section(header: Text(SidebarItem.library.title())) {
            NavigationLink(destination: SavedPostsListView()) {
                Label("Saved Posts", systemImage: "archivebox")
            }.tag("library-saved-posts")
            NavigationLink(destination: SavedCommentsView()) {
                Label("Saved Comments", systemImage: "text.bubble")
            }.tag("library-saved-comments")
            NavigationLink(destination: HistoryView()) {
                Label("History", systemImage: "clock")
            }.tag("library-history")
        }.listItemTint(.redditBlue)
    }

    private var groupsSection: some View {
        Section(header: sectionHeader(SidebarItem.groups.title(), addHelp: "New group") {
            newGroupRequest = NewGroupRequest(subreddit: nil)
        }) {
            ForEach(library.groups) { group in
                NavigationLink(destination: FeedView(title: group.name,
                                                     subreddits: group.subreddits,
                                                     emptyMessage: "This group is empty. Right-click a subscription and choose Add to Group, or use the folder button in a subreddit's info.")) {
                    Label(group.name, systemImage: "folder")
                }
                .tag("group-\(group.id.uuidString)")
                .help(group.subreddits.map { "r/\($0)" }.joined(separator: ", "))
                .contextMenu {
                    Button("Rename…") {
                        groupBeingRenamed = group
                    }
                    if !group.subreddits.isEmpty {
                        Menu("Remove from Group") {
                            ForEach(group.subreddits, id: \.self) { name in
                                Button("r/\(name)") {
                                    library.remove(name, fromGroup: group.id)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Delete Group…") {
                        groupPendingDeletion = group
                    }
                }
            }
        }
    }

    private var subscriptionSection: some View {
        Section(header: sectionHeader(SidebarItem.subscription.title(), addHelp: "Subscribe to a subreddit") {
            isAddPopoverPresented = true
        }
        .popover(isPresented: $isAddPopoverPresented) {
            PopoverSearchSubredditView()
                .frame(width: 320, height: 400)
        }) {
            ForEach(library.subscriptions) { sub in
                SidebarSubredditRow(name: sub.name,
                                    iconURL: sub.iconURL?.absoluteString)
                    .tag(sub.name)
                    .contextMenu {
                        Menu("Add to Group") {
                            GroupMenuItems(subreddit: sub.name) {
                                newGroupRequest = NewGroupRequest(subreddit: sub.name)
                            }
                        }
                        Divider()
                        Button("Unsubscribe") {
                            library.toggleSubscription(to: sub.name)
                        }
                    }
            }
        }
        .listItemTint(.redditBlue)
    }

    @ViewBuilder
    private var recentlyVisitedSection: some View {
        if !localData.recentlyVisited.isEmpty {
            Section(header: Text(SidebarItem.recentlyVisited.title())) {
                ForEach(localData.recentlyVisited) { reddit in
                    SidebarSubredditRow(name: reddit.name, iconURL: reddit.iconImg)
                        .tag("recent-\(reddit.name)")
                }
            }
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String, addHelp: String, add: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            Button(action: add) {
                Image(systemName: "plus.circle")
            }
            .buttonStyle(BorderlessButtonStyle())
            .help(addHelp)
        }
    }

    private func toggleSidebar() {
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
    }
}

struct Sidebar_Previews: PreviewProvider {
    static var previews: some View {
        SidebarView()
    }
}
