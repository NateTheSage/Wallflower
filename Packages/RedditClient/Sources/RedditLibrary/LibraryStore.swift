import Foundation

/// Keeps the library in a JSON file and hands out changes as they happen.
///
/// Every change is written straight away, replacing the whole file in one step, so a crash
/// can never leave it half written. A file that can't be read is renamed and kept rather than
/// overwritten, and a file from a newer version of the app is opened read-only.
public actor LibraryStore {
    public enum StoreError: Error, Equatable, Sendable {
        /// The library file was written by a newer version of the app; changes would lose data.
        case readOnly
    }

    /// Something worth telling the person about that happened while opening the library.
    public enum OpenNote: Equatable, Sendable {
        /// The file couldn't be read. It was renamed to `movedTo` and an empty library started.
        case unreadableFileMovedAside(movedTo: URL)
        /// The file couldn't be read or renamed, so it was left as it is and the library is
        /// read-only until it is moved or fixed.
        case unreadableFileKept(at: URL)
        /// The file was written by a newer version of the app, so the library is read-only.
        case newerVersion(Int)
        /// There was no library yet, so the original RedditOS favorites were brought in.
        case importedLegacyFavorites(count: Int)
    }

    public nonisolated let fileURL: URL
    public private(set) var library: Library
    public private(set) var openNote: OpenNote?
    public private(set) var isReadOnly: Bool

    private let now: @Sendable () -> Date
    private var observers: [UUID: AsyncStream<Library>.Continuation] = [:]

    /// Opens the library at `fileURL`. If there is none yet and `legacyFavoritesURL` points at
    /// the original RedditOS favorites file, those become the first subscriptions.
    public init(fileURL: URL, legacyFavoritesURL: URL? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.fileURL = fileURL
        self.now = now
        let opened = Self.open(fileURL: fileURL, legacyFavoritesURL: legacyFavoritesURL, now: now())
        library = opened.library
        openNote = opened.note
        isReadOnly = opened.readOnly
    }

    /// `~/Library/Application Support/Wallflower/library.json` (or the sandboxed equivalent).
    public static func defaultFileURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(LibraryStore.appFolderName, isDirectory: true)
            .appendingPathComponent("library.json")
    }

    /// The app's folder in Application Support.
    public static let appFolderName = "Wallflower"

    /// Where the original RedditOS (shipped as Curiosity) kept its favorites. It's only found
    /// when this app runs with that app's bundle identifier; otherwise the file can be
    /// brought in with Import.
    public static func legacyFavoritesURL() -> URL? {
        try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("redditOsData")
    }

    // MARK: - Changing

    /// Applies `change` and saves the result. Nothing is written if nothing changed.
    @discardableResult
    public func update<T: Sendable>(_ change: @Sendable (inout Library) throws -> T) throws -> T {
        guard !isReadOnly else { throw StoreError.readOnly }
        var edited = library
        let result = try change(&edited)
        if edited != library {
            try write(edited)
            library = edited
            for observer in observers.values {
                observer.yield(edited)
            }
        }
        return result
    }

    /// The library now, then again after every change.
    public func changes() -> AsyncStream<Library> {
        let (stream, continuation) = AsyncStream<Library>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        observers[id] = continuation
        continuation.yield(library)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    // MARK: - Import and export

    /// The whole library as a JSON file the person can keep or move to another Mac.
    public func exportData() throws -> Data {
        try LibraryTransfer.encode(library, savedAt: now())
    }

    /// Reads `data` in any format `LibraryTransfer` knows and adds what's new. Nothing already
    /// in the library is removed.
    @discardableResult
    public func importData(_ data: Data) throws -> (summary: MergeSummary, format: LibraryTransfer.ImportFormat) {
        let (incoming, format) = try LibraryTransfer.importLibrary(from: data, now: now())
        let summary = try update { library in library.merge(incoming) }
        return (summary, format)
    }

    // MARK: - File

    private func write(_ library: Library) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try LibraryTransfer.encode(library, savedAt: now(), readable: false).write(to: fileURL, options: .atomic)
    }

    private static func open(fileURL: URL, legacyFavoritesURL: URL?, now: Date)
        -> (library: Library, note: OpenNote?, readOnly: Bool) {
        let fileManager = FileManager.default
        if let data = fileManager.contents(atPath: fileURL.path) {
            do {
                return (try LibraryTransfer.decodeDocument(data), nil, false)
            } catch LibraryTransfer.TransferError.newerVersion(let version) {
                return (Library(), .newerVersion(version), true)
            } catch {
                let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
                let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
                do {
                    try fileManager.moveItem(at: fileURL, to: aside)
                    return (Library(), .unreadableFileMovedAside(movedTo: aside), false)
                } catch {
                    // If it can't be moved, don't risk overwriting it.
                    return (Library(), .unreadableFileKept(at: fileURL), true)
                }
            }
        }

        if let legacyURL = legacyFavoritesURL,
           let data = fileManager.contents(atPath: legacyURL.path),
           let imported = try? LibraryTransfer.importLibrary(from: data, now: now),
           imported.1 == .legacyFavorites {
            var library = Library()
            _ = library.merge(imported.0)
            if let encoded = try? LibraryTransfer.encode(library, savedAt: now, readable: false) {
                try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? encoded.write(to: fileURL, options: .atomic)
            }
            return (library, .importedLegacyFavorites(count: library.subscriptions.count), false)
        }
        return (Library(), nil, false)
    }
}
