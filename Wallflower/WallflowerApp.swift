//
//  WallflowerApp.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 08/07/2020.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Backend

@main
struct WallflowerApp: App {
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
            .environment(\.openURL, Self.safeOpenURL)
            .environmentObject(localData)
            .environmentObject(uiState)
            .environmentObject(searchText)
            .sheet(item: $uiState.presentedSheetRoute, content: {
                $0.makeView()
                    .environment(\.openURL, Self.safeOpenURL)
            })
            .alert(isPresented: Binding(get: { libraryMessage != nil },
                                        set: { if !$0 { dismissLibraryMessage() } })) {
                Alert(title: Text(libraryMessage?.title ?? ""),
                      message: Text(libraryMessage?.text ?? ""),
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
                    uiState.selectedSubreddit?.toggleSubscribe()
                }) {
                    if let viewModel = uiState.selectedSubreddit,
                       localLibrary.isSubscribed(to: viewModel.subreddit?.displayName ?? viewModel.name) {
                        Text("Unsubscribe")
                    } else {
                        Text("Subscribe")
                    }
                }
                .disabled(uiState.selectedSubreddit == nil || uiState.selectedSubreddit?.isDefaultChannel == true)
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }
            
            CommandGroup(replacing: .importExport) {
                Button("Import Library…") {
                    LibraryFiles.importLibrary(into: localLibrary)
                }
                .help("Adds subscriptions and saved items from a library export, Reddit's data export CSVs, or a list of subreddits")
                Button("Export Library…") {
                    LibraryFiles.exportLibrary(from: localLibrary)
                }
            }
            
            CommandMenu("Post") {
                Button(action: {
                    uiState.selectedPost?.fechComments()
                }) {
                    Text("Refresh comments")
                }
                .disabled(uiState.selectedPost == nil)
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
        }
        
        Settings {
            SettingsView()
        }
    }
}

extension WallflowerApp {
    /// Opens web links in the browser and ignores everything else (see `LinkSafety`).
    static let safeOpenURL = OpenURLAction { url in
        guard let safe = LinkSafety.openableURL(url) else { return .discarded }
        NSWorkspace.shared.open(safe)
        return .handled
    }
    
    /// One message at a time from the library: errors first, then notices, then anything about
    /// opening the library file.
    private var libraryMessage: (title: String, text: String)? {
        if let error = localLibrary.lastError {
            return ("Library", error)
        }
        if let notice = localLibrary.notice {
            return ("Library", notice)
        }
        if let note = localLibrary.openNoteMessage {
            return ("Your Library", note)
        }
        return nil
    }
    
    private func dismissLibraryMessage() {
        if localLibrary.lastError != nil {
            localLibrary.dismissError()
        } else if localLibrary.notice != nil {
            localLibrary.dismissNotice()
        } else {
            localLibrary.dismissOpenNote()
        }
    }
}

/// Import and export through the standard open and save panels.
private enum LibraryFiles {
    /// Larger files aren't libraries or Reddit exports; refusing them keeps a wrong pick from
    /// filling memory.
    static let maximumImportSize = 50 * 1024 * 1024
    
    static func importLibrary(into library: LocalLibrary) {
        let panel = NSOpenPanel()
        panel.title = "Import Library"
        panel.message = "Choose a Wallflower library export, a CSV from Reddit's data export (subscribed_subreddits.csv, saved_posts.csv, saved_comments.csv), a text file of subreddit names, or the favorites file of the original RedditOS/Curiosity app (redditOsData)."
        panel.prompt = "Import"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maximumImportSize else {
            library.report("Nothing was imported: “\(url.lastPathComponent)” is too large to be a library or a Reddit export.")
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            library.report("Nothing was imported: “\(url.lastPathComponent)” couldn't be read.")
            return
        }
        Task {
            await library.importData(data)
        }
    }
    
    static func exportLibrary(from library: LocalLibrary) {
        let panel = NSSavePanel()
        panel.title = "Export Library"
        panel.message = "Saves your subscriptions, groups, saved items and history as a JSON file. Offline copies of saved posts aren't included."
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Wallflower Library.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let data = try await library.exportData()
                try data.write(to: url, options: .atomic)
            } catch {
                await MainActor.run {
                    library.report("The library couldn't be exported. \(error.localizedDescription)")
                }
            }
        }
    }
}
