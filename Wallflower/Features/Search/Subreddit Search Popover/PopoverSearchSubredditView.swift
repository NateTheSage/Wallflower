//
//  SearchSubredditsPopover.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 09/07/2020.
//

import SwiftUI
import Backend

struct PopoverSearchSubredditView: View {
    @ObservedObject private var library = LocalLibrary.shared
    @StateObject private var viewModel = QuickSearchState()
    
    var body: some View {
        List {
            TextField("Search subreddits", text: $viewModel.searchText)
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .padding(.vertical, 8)
            if viewModel.isLoading {
                LoadingRow(text: nil)
            } else if let results = viewModel.results {
                if results.isEmpty {
                    Text(viewModel.errorMessage ?? "No subreddits match “\(viewModel.searchText)”.")
                        .foregroundColor(.secondary)
                }
                ForEach(results) { result in
                    HStack {
                        PopoverSearchSubredditRow(subreddit: result)
                        Button {
                            library.toggleSubscription(to: result.name, iconURL: result.iconImg)
                        } label: {
                            Image(systemName: library.isSubscribed(to: result.name) ? "checkmark.circle.fill" : "plus.circle")
                                .imageScale(.large)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        .help(library.isSubscribed(to: result.name) ? "Unsubscribe" : "Subscribe")
                    }
                }
            } else {
                Text("Type a name or topic, then click + to subscribe.")
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Subscribe")
    }
}

struct SearchSheet_Previews: PreviewProvider {
    static var previews: some View {
        PopoverSearchSubredditView()
    }
}
