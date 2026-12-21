import Foundation

/// Reads and writes libraries: the app's own file and export format, and the formats people
/// bring with them.
public enum LibraryTransfer {
    public static let formatName = "wallflower-library"
    /// The name used before the app became Wallflower; files saved with it still open.
    static let earlierFormatNames: Set<String> = ["redditos-library"]
    /// The version this code writes. Files with a higher version are opened read-only.
    public static let currentVersion = 1

    public enum ImportFormat: Equatable, Sendable {
        /// This app's own export (also its storage file).
        case libraryExport
        /// The favorites file the original RedditOS kept (`redditOsData`).
        case legacyFavorites
        /// `subscribed_subreddits.csv` from Reddit's personal data export.
        case redditSubscriptionsCSV
        /// `saved_posts.csv` or `saved_comments.csv` from Reddit's personal data export.
        case redditSavedCSV
        /// Subreddit names or links, one per line or separated by commas, spaces or `+`.
        case subredditList
    }

    public enum TransferError: Error, Equatable, Sendable {
        case newerVersion(Int)
        case nothingFound
    }

    // MARK: - Export

    struct Document: Codable {
        var format: String
        var version: Int
        var savedAt: Date
        var library: Library
    }

    /// The library as JSON, in the format both the storage file and exports use. Exports are
    /// indented for people to read; the storage file is compact, since it is rewritten often.
    public static func encode(_ library: Library, savedAt: Date, readable: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = readable ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Document(format: formatName, version: currentVersion, savedAt: savedAt, library: library))
    }

    /// Reads this app's own format. Throws `TransferError.newerVersion` for files written by a
    /// newer version of the app, and a decoding error for anything else that isn't one.
    public static func decodeDocument(_ data: Data) throws -> Library {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let header = try decoder.decode(Header.self, from: data)
        guard header.format == formatName || earlierFormatNames.contains(header.format) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Not a \(formatName) file"))
        }
        guard header.version <= currentVersion else {
            throw TransferError.newerVersion(header.version)
        }
        return try decoder.decode(Document.self, from: data).library
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    // MARK: - Import

    /// Works out what `data` is and reads it into a library, ready to merge into the person's
    /// own. Imported saved items get save dates just before `now`, in file order.
    public static func importLibrary(from data: Data, now: Date) throws -> (Library, ImportFormat) {
        do {
            return (try decodeDocument(data), .libraryExport)
        } catch TransferError.newerVersion(let version) {
            throw TransferError.newerVersion(version)
        } catch {
            // Not this app's format: try the others.
        }
        if let legacy = try? JSONDecoder().decode(LegacyFavorites.self, from: data) {
            var library = Library()
            for (offset, favorite) in legacy.favorites.enumerated() {
                library.subscribe(to: favorite.name,
                                  iconURL: favorite.iconImg.flatMap { $0.isEmpty ? nil : URL(string: $0) },
                                  at: now.addingTimeInterval(-Double(offset)))
            }
            guard !library.subscriptions.isEmpty else { throw TransferError.nothingFound }
            return (library, .legacyFavorites)
        }

        let text = String(decoding: data, as: UTF8.self)
        let rows = CSV.parse(text)
        if let header = rows.first.map({ $0.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } }) {
            if let column = header.firstIndex(of: "subreddit") {
                var library = Library()
                for (offset, row) in rows.dropFirst().enumerated() where column < row.count {
                    library.subscribe(to: row[column], at: now.addingTimeInterval(-Double(offset)))
                }
                guard !library.subscriptions.isEmpty else { throw TransferError.nothingFound }
                return (library, .redditSubscriptionsCSV)
            }
            if let idColumn = header.firstIndex(of: "id"), let linkColumn = header.firstIndex(of: "permalink") {
                let library = savedItems(from: rows.dropFirst(), idColumn: idColumn, linkColumn: linkColumn, now: now)
                guard !library.savedPosts.isEmpty || !library.savedComments.isEmpty else { throw TransferError.nothingFound }
                return (library, .redditSavedCSV)
            }
        }

        var library = Library()
        for (offset, name) in SubredditName.parseList(text).enumerated() {
            library.subscribe(to: name, at: now.addingTimeInterval(-Double(offset)))
        }
        guard !library.subscriptions.isEmpty else { throw TransferError.nothingFound }
        return (library, .subredditList)
    }

    private struct LegacyFavorites: Decodable {
        struct Favorite: Decodable {
            var name: String
            var iconImg: String?
        }
        var favorites: [Favorite]
    }

    private static func savedItems(from rows: ArraySlice<[String]>, idColumn: Int, linkColumn: Int, now: Date) -> Library {
        var library = Library()
        for (offset, row) in rows.enumerated() where idColumn < row.count && linkColumn < row.count {
            let id = row[idColumn].trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { continue }
            let permalink = Permalink(row[linkColumn])
            let savedAt = now.addingTimeInterval(-Double(offset))
            if permalink.isComment {
                library.save(SavedComment(id: id, subreddit: permalink.subreddit, permalink: permalink.path, savedAt: savedAt))
            } else {
                library.save(SavedPost(id: id, subreddit: permalink.subreddit, permalink: permalink.path, savedAt: savedAt))
            }
        }
        return library
    }
}

/// The parts of a Reddit permalink such as `/r/swift/comments/abc123/some_title/def456/`.
struct Permalink {
    /// The path, starting with `/r/`, whatever host the link had.
    let path: String
    let subreddit: String?
    /// True when the link points at a comment rather than a post.
    let isComment: Bool

    init(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if let range = text.range(of: #"^(https?://)?([a-z]+\.)?reddit\.com"#, options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
        }
        if !text.hasPrefix("/") { text = "/" + text }
        path = text
        let parts = text.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0].lowercased() == "r" {
            subreddit = SubredditName.normalize(parts[1])
        } else {
            subreddit = nil
        }
        // r / <sub> / comments / <post> / <slug> / <comment>
        if let comments = parts.firstIndex(of: "comments") {
            isComment = parts.count - comments >= 4
        } else {
            isComment = false
        }
    }
}

/// A small CSV reader: commas, double-quoted fields with "" escapes, and LF or CRLF line ends.
enum CSV {
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar? = nil

        func endRow() {
            row.append(field)
            field = ""
            if !(row.count == 1 && row[0].isEmpty) {
                rows.append(row)
            }
            row = []
        }

        while let scalar = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if scalar == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" {
                            field.unicodeScalars.append("\"")
                        } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"" where field.isEmpty:
                inQuotes = true
            case ",":
                row.append(field)
                field = ""
            case "\r":
                break
            case "\n":
                endRow()
            default:
                field.unicodeScalars.append(scalar)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            endRow()
        }
        return rows
    }
}
