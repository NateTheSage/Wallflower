//
//  GeneralTabView.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 17/05/2021.
//

import SwiftUI
import Backend

struct GeneralTabView: View {
    @AppStorage(SettingsKey.subreddit_display_mode) private var displayMode: SubredditPostRow.DisplayMode = .large
    @AppStorage(SettingsKey.subreddit_defaut_sort_order) private var sortOrder: SubredditViewModel.SortOrder = .hot
    @AppStorage(SettingsKey.link_previews_enabled) private var linkPreviews = false
    @AppStorage(CookiePolicy.defaultsKey) private var cookiePolicy: CookiePolicy = CookiePolicy.defaultPolicy
    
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
            }
        }
        .padding()
        .frame(width: 420, height: 330)
    }
}

struct GeneralTabView_Previews: PreviewProvider {
    static var previews: some View {
        GeneralTabView()
    }
}

