//
//  SearchSubredditsViewModel.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 09/07/2020.
//

import Foundation
import SwiftUI
import Combine
import Backend

class QuickSearchState: ObservableObject {
    @Published var searchText = ""
    @Published var results: [SubredditSmall]?
    @Published var postResults: [SubredditPost]?
    @Published var filteredSubscriptions: [LibrarySubreddit]?
    @Published var trending: TrendingSubreddits?
    @Published var isLoading = false
    /// Why the last search found nothing, when it failed rather than came back empty.
    @Published var errorMessage: String?
    
    private var subredditSearchPublisher: AnyPublisher<ListingResponse<Subreddit>, Never>?
    private var postSearchPublisher: AnyPublisher<ListingResponse<SubredditPost>, Never>?
    private var cancellableSet: Set<AnyCancellable> = Set()
    private var searchCancellable: AnyCancellable?
    
    init() {
        $searchText
            .subscribe(on: DispatchQueue.global())
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink(receiveValue: { [weak self] text in
                if text.isEmpty {
                    self?.searchCancellable?.cancel()
                    self?.isLoading = false
                    self?.errorMessage = nil
                    self?.results = nil
                    self?.postResults = nil
                } else {
                    self?.isLoading = true
                    self?.search(with: text)
                }
            })
            .store(in: &cancellableSet)
        
        $searchText
            .receive(on: DispatchQueue.main)
            .sink(receiveValue: { [weak self] text in
                guard let w = self else { return }
                if text.isEmpty {
                    w.filteredSubscriptions = nil
                } else {
                    w.filteredSubscriptions = LocalLibrary.shared.subscriptions.filter{ $0.name.lowercased().contains(text.lowercased()) }
                }
            })
            .store(in: &cancellableSet)
    }
    
    private func search(with text: String) {
        searchCancellable?.cancel()
                
        subredditSearchPublisher = Subreddit.search(query: text)
        
        postSearchPublisher = API.shared.request(endpoint: .search, params: ["q": text])
            .subscribe(on: DispatchQueue.global())
            .catch { Just(ListingResponse(error: $0.userMessage)) }
            .eraseToAnyPublisher()
        
        searchCancellable = Publishers.Zip(subredditSearchPublisher!,
                                           postSearchPublisher!)
            .receive(on: DispatchQueue.main)
            .sink(receiveValue: { [weak self] subreddits, posts in
                self?.results = subreddits.data?.children.map{ SubredditSmall.makeSubredditSmall(with: $0.data) } ?? []
                self?.postResults = posts.data?.children.map{ $0.data } ?? []
                self?.errorMessage = subreddits.errorMessage ?? posts.errorMessage
                self?.isLoading = false
            })
        
    }
    
    public func fetchTrending() {
        TrendingSubreddits.fetch()
            .subscribe(on: DispatchQueue.global())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] trending in
                self?.trending = trending
            }
            .store(in: &cancellableSet)
    }
}
