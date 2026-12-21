import Foundation
import Combine

/// Small things kept between launches that aren't part of the library: the recently visited
/// subreddits.
///
/// The original RedditOS, which this app is a fork of, kept favorites here too. Favorites are
/// now subscriptions in the library. If this file has any, they are read and written back
/// unchanged so the file stays readable by `LibraryStore`'s import.
public class LocalDataStore: ObservableObject, PersistentDataStore {
    public static let shared = LocalDataStore()
    
    private var legacyFavorites: [SubredditSmall] = []
    
    @Published public private(set) var recentlyVisited: [SubredditSmall] = [] {
        didSet {
            saveData()
        }
    }
    
    let persistedDataFilename = "redditOsData"
    typealias DataType = SavedData
    
    struct SavedData: Codable {
        let favorites: [SubredditSmall]
        let recentlyVisited: [SubredditSmall]?
    }
    
    public init() {
        let data = restorePersistedData()
        self.legacyFavorites = data?.favorites ?? []
        self.recentlyVisited = data?.recentlyVisited ?? []
    }
    
    public func add(recent: SubredditSmall) {
        var edit = recentlyVisited
        edit.removeAll(where: { $0.name.lowercased() == recent.name.lowercased() })
        edit.insert(recent, at: 0)
        if edit.count > 5 {
            edit.removeLast(edit.count - 5)
        }
        guard edit != recentlyVisited else { return }
        recentlyVisited = edit
    }
    
    /// Forgets the recently visited subreddits.
    public func clearRecentlyVisited() {
        recentlyVisited = []
    }
    
    // MARK: - Private
    
    private func saveData() {
        persistData(data: SavedData(favorites: legacyFavorites, recentlyVisited: recentlyVisited))
    }
}
