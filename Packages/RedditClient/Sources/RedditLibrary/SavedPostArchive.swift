import Foundation

/// Offline copies of saved posts: each post's page (post and comments, as Reddit sent them)
/// and the Reddit-hosted images in it.
///
/// Layout: `<folder>/<t3_id>/post.json` and `<folder>/<t3_id>/media/<name>`. A post is written
/// to a temporary folder first and moved into place in one step, so a half-finished download
/// never looks like a saved post.
public actor SavedPostArchive {
    public nonisolated let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// `~/Library/Application Support/Wallflower/Saved Posts` (or the sandboxed equivalent).
    public static func defaultFolder() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent(LibraryStore.appFolderName, isDirectory: true)
            .appendingPathComponent("Saved Posts", isDirectory: true)
    }

    public enum ArchiveError: Error, Equatable, Sendable {
        case invalidPostID
    }

    /// Stores `document` (the post's page as JSON) and its media, replacing any earlier copy.
    /// `media` holds files in memory; `mediaFiles` holds downloaded files, which are moved in.
    public func store(postID: String, document: Data, media: [URL: Data] = [:], mediaFiles: [URL: URL] = [:]) throws {
        guard let postFolder = postFolder(for: postID) else { throw ArchiveError.invalidPostID }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        let staging = folder.appendingPathComponent(".partial-\(UUID().uuidString)", isDirectory: true)
        let mediaFolder = staging.appendingPathComponent("media", isDirectory: true)
        try fileManager.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        do {
            try document.write(to: staging.appendingPathComponent("post.json"))
            for (url, data) in media {
                try data.write(to: mediaFolder.appendingPathComponent(Self.mediaFileName(for: url)))
            }
            for (url, file) in mediaFiles {
                let destination = mediaFolder.appendingPathComponent(Self.mediaFileName(for: url))
                if fileManager.fileExists(atPath: destination.path) {
                    try fileManager.removeItem(at: destination)
                }
                try fileManager.moveItem(at: file, to: destination)
            }
            if fileManager.fileExists(atPath: postFolder.path) {
                try fileManager.removeItem(at: postFolder)
            }
            try fileManager.moveItem(at: staging, to: postFolder)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    public func delete(postID: String) throws {
        guard let postFolder = postFolder(for: postID) else { throw ArchiveError.invalidPostID }
        if FileManager.default.fileExists(atPath: postFolder.path) {
            try FileManager.default.removeItem(at: postFolder)
        }
    }

    /// The saved page for `postID`, if there is one.
    public nonisolated func document(for postID: String) -> Data? {
        guard let postFolder = postFolder(for: postID) else { return nil }
        return FileManager.default.contents(atPath: postFolder.appendingPathComponent("post.json").path)
    }

    public nonisolated func contains(postID: String) -> Bool {
        guard let postFolder = postFolder(for: postID) else { return false }
        return FileManager.default.fileExists(atPath: postFolder.appendingPathComponent("post.json").path)
    }

    /// The saved file for the image at `remote` in post `postID`, if it was downloaded. The
    /// app can show this instead of loading the image from the network.
    public nonisolated func localFile(for remote: URL, postID: String) -> URL? {
        guard let postFolder = postFolder(for: postID) else { return nil }
        let file = postFolder.appendingPathComponent("media", isDirectory: true)
            .appendingPathComponent(Self.mediaFileName(for: remote))
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// The disk space all saved posts use, in bytes.
    public nonisolated func totalSize() -> Int {
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total = 0
        for case let url as URL in enumerator {
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    /// Only real post ids become folder names, so an id can never point outside the archive.
    nonisolated func postFolder(for postID: String) -> URL? {
        guard let fullname = Sanitize.fullname(postID, kind: "t3_") else { return nil }
        return folder.appendingPathComponent(fullname, isDirectory: true)
    }

    /// A stable file name for a media address: a hash of the address plus its extension.
    static func mediaFileName(for url: URL) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in url.absoluteString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let ext = url.pathExtension.lowercased()
        let safeExt = ext.range(of: #"^[a-z0-9]{1,5}$"#, options: .regularExpression) != nil ? ext : "bin"
        return String(format: "%016llx", hash) + "." + safeExt
    }
}
