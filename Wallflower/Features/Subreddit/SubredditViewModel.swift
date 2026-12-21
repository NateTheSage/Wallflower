//
//  SubredditViewModel.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 09/07/2020.
//

import Foundation
import SwiftUI
import Combine
import Backend

class SubredditViewModel: ObservableObject {
    enum SortOrder: String, CaseIterable {
        case hot, new, top, rising
    }
    
    let name: String
        
    @Published var subreddit: Subreddit?
    @Published var listings: [SubredditPost]?
    @Published var searchResults: [SubredditPost]?
    
    @Published var searchText = ""
    @Published var isSearchLoading = false
    /// Why the posts (or search results) couldn't be loaded.
    @Published var errorMessage: String?
    @Published var searchErrorMessage: String?
    /// False once Reddit has no more pages.
    @Published var hasMoreListings = true
    @Published var hasMoreSearchResults = true
    private var listingsRequest: AnyCancellable?
    
    @AppStorage(SettingsKey.subreddit_defaut_sort_order) var sortOrder = SortOrder.hot {
        didSet {
            listings = nil
            fetchListings(after: nil)
        }
    }
    
    private var postsSearchPublisher: AnyPublisher<ListingResponse<SubredditPost>, Never>?
    private var cancellableSet: Set<AnyCancellable> = Set()
    
    private let localData: LocalDataStore
    
    init(name: String, localData: LocalDataStore = .shared) {
        self.name = name
        self.localData = localData
        
        $searchText
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .removeDuplicates()
            .compactMap{ $0 }
            .sink(receiveValue: { [weak self] text in
                if text.isEmpty {
                    self?.isSearchLoading = false
                    self?.searchResults = nil
                } else {
                    self?.isSearchLoading = true
                    self?.fetchSearch(text: text, after: nil)
                }
            })
            .store(in: &cancellableSet)
    }
    
    func fetchAbout() {
        Subreddit.fetchAbout(name: name)
           .receive(on: DispatchQueue.main)
            .compactMap{ $0?.data }
           .sink { [weak self] subreddit in
                self?.subreddit = subreddit
                self?.localData.add(recent: SubredditSmall.makeSubredditSmall(with: subreddit))
           }
           .store(in: &cancellableSet)
    }
    
    func fetchListings(after: String?) {
        if after == nil {
            // A first page (new sort, refresh, retry) replaces whatever was loading.
            listingsRequest?.cancel()
            hasMoreListings = true
        } else if listingsRequest != nil {
            // The list asks again each time its last row appears; one request at a time is enough.
            return
        }
        errorMessage = nil
        listingsRequest = SubredditPost.fetch(subreddit: name,
                            sort: sortOrder.rawValue,
                            after: after)
            .receive(on: DispatchQueue.main)
            .sink{ [weak self] response in
                guard let self = self else { return }
                self.listingsRequest = nil
                guard let data = response.data else {
                    self.errorMessage = response.errorMessage ?? "Reddit didn't send any posts."
                    return
                }
                let listings = data.children.map{ $0.data }
                self.hasMoreListings = data.after != nil && !listings.isEmpty
                if after != nil {
                    self.listings?.append(contentsOf: listings)
                } else if self.listings == nil {
                    self.listings = listings
                }
            }
    }
    
    func fetchSearch(text: String, after: String?) {
        var params = ["q": text, "restrict_sr": "1"]
        if let after = after {
            params["after"] = after
        }
        postsSearchPublisher = API.shared.request(endpoint: .searchPosts(name: name), params: params)
            .subscribe(on: DispatchQueue.global())
            .catch { Just(ListingResponse(error: $0.userMessage)) }
            .eraseToAnyPublisher()
        
        searchErrorMessage = nil
        postsSearchPublisher?.receive(on: DispatchQueue.main)
            .sink(receiveValue: { [weak self] response in
                guard let self = self else { return }
                self.isSearchLoading = false
                guard let data = response.data else {
                    self.searchErrorMessage = response.errorMessage ?? "The search didn't work."
                    if after == nil {
                        self.searchResults = []
                    }
                    return
                }
                let results = data.children.map{ $0.data }
                self.hasMoreSearchResults = data.after != nil && !results.isEmpty
                if after != nil {
                    self.searchResults?.append(contentsOf: results)
                } else {
                    self.searchResults = results
                }
            })
            .store(in: &cancellableSet)
    }
    
    /// The front-page listings (hot, best, new…), which aren't subreddits.
    var isDefaultChannel: Bool {
        UIState.DefaultChannels(rawValue: name) != nil
    }
    
    /// Subscriptions are kept on this Mac; nothing is sent to Reddit.
    func toggleSubscribe() {
        LocalLibrary.shared.toggleSubscription(to: subreddit?.displayName ?? name,
                                               iconURL: subreddit?.iconImg)
    }
}
