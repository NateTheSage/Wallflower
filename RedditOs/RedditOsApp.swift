//
//  RedditOsApp.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 08/07/2020.
//

import AppKit
import SwiftUI
import Backend

@main
struct RedditOsApp: App {
    @StateObject private var uiState = UIState()
    @StateObject private var localData = LocalDataStore.shared
    @StateObject private var localLibrary = LocalLibrary.shared
    private let searchText = QuickSearchState()
    
    @SceneBuilder
    var body: some Scene {
        WindowGroup {
            NavigationView {
                SidebarView()
                ProgressView()
                PostNoSelectionPlaceholder()
                .toolbar {
                    PostDetailToolbar(shareURL: nil)
                }
            }
            .frame(minWidth: 1300, minHeight: 600)
            .environmentObject(localData)
            .environmentObject(OauthClient.shared)
            .environmentObject(CurrentUserStore.shared)
            .environmentObject(uiState)
            .environmentObject(searchText)
            .onOpenURL { url in
                OauthClient.shared.handleNextURL(url: url)
            }
            .sheet(item: $uiState.presentedSheetRoute, content: { $0.makeView() })
            .alert(isPresented: Binding(get: { localLibrary.lastError != nil },
                                        set: { if !$0 { localLibrary.dismissError() } })) {
                Alert(title: Text("Library"),
                      message: Text(localLibrary.lastError ?? ""),
                      dismissButton: .default(Text("OK")))
            }
        }
        .commands {
            CommandMenu("Subreddit") {
                Button(action: {
                    uiState.selectedSubreddit?.listings = nil
                    uiState.selectedSubreddit?.fetchListings(after: nil)
                }) {
                    Text("Refresh")
                }
                .disabled(uiState.selectedSubreddit == nil)
                .keyboardShortcut("r", modifiers: [.command])
                
                Divider()
                
                Button(action: {
                    if let subreddit = uiState.selectedSubreddit?.subreddit {
                        let small = SubredditSmall.makeSubredditSmall(with: subreddit)
                        if localData.favorites.contains(small) {
                            localData.remove(favorite: small)
                        } else {
                            localData.add(favorite: small)
                        }
                    }

                }) {
                    Text("Toggle favorite")
                }
                .disabled(uiState.selectedSubreddit == nil)
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }
            
            CommandMenu("Post") {
                Button(action: {
                    uiState.selectedPost?.fechComments()
                }) {
                    Text("Refresh comments")
                }
                .disabled(uiState.selectedPost != nil)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                
                Button(action: {
                    uiState.selectedPost?.toggleSave()
                }) {
                    if let post = uiState.selectedPost?.post, localLibrary.isSaved(post) {
                        Text("Remove Saved Copy")
                    } else {
                        Text("Save Offline")
                    }
                }
                .disabled(uiState.selectedPost == nil)
                .keyboardShortcut("s", modifiers: .command)
            }
            
            #if DEBUG
            CommandMenu("Debug") {
                Button(action: {
                    switch OauthClient.shared.authState {
                    case let .authenthicated(token):
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(token, forType: .string)
                    default:
                        break
                    }
                }) {
                    Text("Copy oauth token to pasteboard")
                }
            }
            #endif
        }
        
        Settings {
            SettingsView()
        }
    }
}
