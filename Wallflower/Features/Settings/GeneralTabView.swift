//
//  GeneralTabView.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 17/05/2021.
//

import SwiftUI
import Backend
import Kingfisher

struct GeneralTabView: View {
    @AppStorage(SettingsKey.subreddit_display_mode) private var displayMode: SubredditPostRow.DisplayMode = .large
    @AppStorage(SettingsKey.subreddit_defaut_sort_order) private var sortOrder: SubredditViewModel.SortOrder = .hot
    @AppStorage(SettingsKey.link_previews_enabled) private var linkPreviews = false
    @AppStorage(CookiePolicy.defaultsKey) private var cookiePolicy: CookiePolicy = CookiePolicy.defaultPolicy
    @AppStorage(SettingsKey.save_external_media) private var saveExternalMedia = false
    @State private var isConfirmingClear = false
    @State private var didClear = false
    
    var body: some View {
        Form {
            Section(header: Text("Default Subreddit settings")) {
                
                Picker("Display layout style", selection: $displayMode) {
                    ForEach(SubredditPostRow.DisplayMode.allCases, id: \.self) { mode in
                        Label(mode.rawValue, systemImage: mode.symbol()).tag(mode)
                    }
                }
                
                Picker(selection: $sortOrder, label: Text("Sort order")) {
                    ForEach(SubredditViewModel.SortOrder.allCases, id: \.self) { sort in
                        Text(sort.rawValue.capitalized).tag(sort)
                    }
                }
                
            }

            Section(header: Text("Privacy")) {
                Toggle("Show link previews", isOn: $linkPreviews)
                Text("A preview loads the linked page as soon as you open a post, which shows that site your IP address.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Picker("Reddit cookies", selection: $cookiePolicy) {
                    ForEach(CookiePolicy.allCases, id: \.self) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .onChange(of: cookiePolicy) { policy in
                    Task { await RedditClient.shared.setCookiePolicy(policy) }
                }
                Text("Keeping cookies looks most like an ordinary browser, but lets Reddit recognise you from one day to the next.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                
                Toggle("Save images from other sites", isOn: $saveExternalMedia)
                Text("When you save a post, images on Reddit's own servers are always saved. This also saves images hosted elsewhere (such as Imgur), which shows those sites your IP address.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                
                HStack {
                    Button("Clear History and Cache…") {
                        isConfirmingClear = true
                    }
                    if didClear {
                        Label("Cleared", systemImage: "checkmark")
                            .foregroundColor(.secondary)
                    }
                }
                Text("Clears your reading history, recently visited subreddits, Reddit cookies and cached images. Subscriptions, groups and saved posts stay.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding()
        .frame(width: 460, height: 520)
        .alert(isPresented: $isConfirmingClear) {
            Alert(title: Text("Clear history and cache?"),
                  message: Text("Your reading history, recently visited subreddits, Reddit cookies and cached images will be removed. This can't be undone."),
                  primaryButton: .destructive(Text("Clear"), action: clearHistoryAndCache),
                  secondaryButton: .cancel())
        }
    }
}

extension GeneralTabView {
    private func clearHistoryAndCache() {
        LocalLibrary.shared.clearBrowsingData()
        KingfisherManager.shared.cache.clearMemoryCache()
        KingfisherManager.shared.cache.clearDiskCache()
        didClear = true
    }
}

struct GeneralTabView_Previews: PreviewProvider {
    static var previews: some View {
        GeneralTabView()
    }
}

