//
//  Sidebar.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 08/07/2020.
//

import SwiftUI
import Backend
import UI

struct SidebarView: View {
    @EnvironmentObject private var uiState: UIState
    @EnvironmentObject private var localData: LocalDataStore
    @EnvironmentObject private var currentUser: CurrentUserStore
    @ObservedObject private var library = LocalLibrary.shared
        
    @State private var isSearchPopoverPresented = false
    @State private var isHovered = false
    @State private var isInEditMode = false
    
    init() {
        
    }
    var body: some View {
        List(selection: $uiState.sidebarSelection) {
            mainSection
            accountSection
            recentlyVisitedSection
            favoritesSection
            subscriptionSection
            multiSection
        }
        .listStyle(.sidebar)
        .whenHovered({ hovered in
            isHovered = hovered
        })
        .toolbar {
            ToolbarItemGroup {
                Button(action: toggleSidebar, label: {
                    Image(systemName: "sidebar.left")
                })
            }
        }
    }
    
    
    private var subscriptionsHeader: some View {
        Text(SidebarItem.subscription.title())
    }
    
    private var favoritesHeader: some View {
        HStack(spacing: 8) {
            Text(SidebarItem.favorites.title())
            if isHovered {
                Button {
                    isSearchPopoverPresented = true
                } label: {
                    Image(systemName: "plus.circle")
                        .imageScale(.large)
                        .foregroundColor(.blue)
                }
                .buttonStyle(BorderlessButtonStyle())
                .popover(isPresented: $isSearchPopoverPresented) {
                    PopoverSearchSubredditView()
                }
                
                Button {
                    isInEditMode.toggle()
                } label: {
                    Image(systemName: isInEditMode ? "trash.circle.fill" : "trash.circle")
                        .imageScale(.large)
                        .foregroundColor(.blue)
                }
                .buttonStyle(BorderlessButtonStyle())
            }

        }
    }
    
    private var mainSection: some View {
        Section(header: Text(SidebarItem.home.title())) {
            NavigationLink(destination: QuickSearchFullResultsView(),
                           isActive: uiState.isSearchActive,
                           label: {
                            Label("Search", systemImage: "magnifyingglass")
                           })
                .tag(UIState.Constants.searchTag)
            ForEach(UIState.DefaultChannels.allCases, id: \.self) { item in
                NavigationLink(destination:
                                SubredditPostsListView(name: item.rawValue)
                                .equatable()) {
                    Label(LocalizedStringKey(item.rawValue.capitalized), systemImage: item.icon())
                }.tag(item.rawValue)
            }.animation(nil, value: isHovered)
        }
    }
    
    private var accountSection: some View {
        Section(header: Text("Library")) {
            NavigationLink(destination: SavedPostsListView()) {
                Label("Saved offline", systemImage: "archivebox")
            }.tag("Saved")
        }.listItemTint(.redditBlue)
    }
    
    private var favoritesSection: some View {
        Section(header: favoritesHeader) {
            ForEach(localData.favorites) { reddit in
                HStack {
                    SidebarSubredditRow(name: reddit.name,
                                        iconURL: reddit.iconImg)
                        .tag("local\(reddit.name)")
                    if isInEditMode {
                        Spacer()
                        Button {
                            localData.remove(favorite: reddit)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .imageScale(.large)
                                .foregroundColor(.red)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                }
            }.animation(nil, value: isHovered)
        }
        .listItemTint(.redditGold)
        .animation(.easeInOut, value: isHovered)
    }
    
    private var recentlyVisitedSection: some View {
        Section(header: Text(SidebarItem.recentlyVisited.title())) {
            ForEach(localData.recentlyVisited) { reddit in
                SidebarSubredditRow(name: reddit.name, iconURL: reddit.iconImg)
            }
        }
    }
    
    @ViewBuilder
    private var subscriptionSection: some View {
        if !library.subscriptions.isEmpty {
            Section(header: subscriptionsHeader) {
                ForEach(library.subscriptions) { sub in
                    SidebarSubredditRow(name: sub.name,
                                        iconURL: sub.iconURL?.absoluteString)
                        .tag(sub.name)
                        .contextMenu {
                            Button("Unsubscribe") {
                                library.toggleSubscription(to: sub.name)
                            }
                        }
                }
            }.listItemTint(.redditBlue)
        }
    }
    
    @ViewBuilder
    private var multiSection: some View {
        if currentUser.user != nil && !currentUser.multi.isEmpty {
            Section(header: Text(SidebarItem.multi.title())) {
                ForEach(currentUser.multi) { multi in
                    SidebarMultiView(multi: multi)
                }
            }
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
