import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Downloads images, videos and audio for saving posts.
///
/// - It never sends cookies, a Referer, or anything else that identifies the person beyond the
///   browser-like User-Agent, and it keeps no cache.
/// - Each download states what kind of address it may fetch, and redirects are only followed
///   to addresses of the same kind, so a Reddit media address can't bounce the app to another
///   site.
/// - Files go to disk, not memory, and anything over the size limit is refused.
public final class MediaDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public enum Kind: Sendable {
        /// Files on Reddit's own media servers (i.redd.it, v.redd.it, preview.redd.it…).
        case redditMedia
        /// Images on other sites, such as Imgur. Only https, only real images, and never
        /// addresses on the local network.
        case externalImage
    }

    private let userAgent: String
    private let acceptLanguage: String
    private var session: URLSession!
    private let lock = NSLock()

    /// `baseConfiguration` lets tests supply their own URL protocol; cookie and cache settings
    /// are always replaced.
    public init(baseConfiguration: URLSessionConfiguration? = nil, userAgent: String, acceptLanguage: String) {
        self.userAgent = userAgent
        self.acceptLanguage = acceptLanguage
        super.init()
        let configuration = baseConfiguration ?? URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    // MARK: - Which addresses are allowed

    public static func isAllowed(_ url: URL, kind: Kind) -> Bool {
        switch kind {
        case .redditMedia:
            return RedditClient.isRedditMediaURL(url)
        case .externalImage:
            return isPublicHTTPS(url)
        }
    }

    /// https on the default port, no user name or password, and a host name that isn't an IP
    /// address or a local name, so a hostile post can't point the app at devices on the
    /// person's network.
    static func isPublicHTTPS(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty, host.contains(".") else {
            return false
        }
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) {
            return false
        }
        let localSuffixes = ["localhost", ".local", ".localdomain", ".internal", ".lan", ".home.arpa", ".arpa"]
        return !localSuffixes.contains { host == $0 || host.hasSuffix($0) }
    }

    static func isAcceptable(mimeType: String?, kind: Kind) -> Bool {
        let type = mimeType?.lowercased() ?? ""
        switch kind {
        case .redditMedia:
            if type.isEmpty { return true }
            return type.hasPrefix("image/") || type.hasPrefix("video/") || type.hasPrefix("audio/")
                || type == "application/octet-stream" || type == "binary/octet-stream"
        case .externalImage:
            return type.hasPrefix("image/")
        }
    }

    // MARK: - Downloading

    /// What one download is doing; touched only from the session's delegate queue, apart from
    /// creation.
    private final class Transfer {
        let kind: Kind
        let maxBytes: Int
        let destination: URL
        var file: FileHandle?
        var written = 0
        var failure: Error?
        let continuation: CheckedContinuation<URL, Error>

        init(kind: Kind, maxBytes: Int, destination: URL, continuation: CheckedContinuation<URL, Error>) {
            self.kind = kind
            self.maxBytes = maxBytes
            self.destination = destination
            self.continuation = continuation
        }
    }

    private var transfers: [Int: Transfer] = [:]

    /// Downloads `url` to a temporary file and returns it; the caller moves or deletes it.
    public func download(_ url: URL, kind: Kind, maxBytes: Int) async throws -> URL {
        guard Self.isAllowed(url, kind: kind) else {
            throw RedditClientError.forbidden(reason: kind == .redditMedia ? "not a Reddit media address" : "not a public https address")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(acceptLanguage, forHTTPHeaderField: "Accept-Language")
        request.setValue(kind == .externalImage ? "image/*" : "image/*,video/*,audio/*;q=0.9,*/*;q=0.5",
                         forHTTPHeaderField: "Accept")
        try Task.checkCancellation()

        let session = self.session!
        let handle = DownloadHandle()
        let extensionHint = url.pathExtension.range(of: #"^[A-Za-z0-9]{1,5}$"#, options: .regularExpression) != nil
            ? url.pathExtension : "bin"
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallflower-media-\(UUID().uuidString)")
            .appendingPathExtension(extensionHint)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let task = session.dataTask(with: request)
                lock.lock()
                transfers[task.taskIdentifier] = Transfer(kind: kind, maxBytes: maxBytes,
                                                          destination: destination, continuation: continuation)
                lock.unlock()
                handle.start(task)
            }
        } onCancel: {
            handle.cancel()
        }
    }

    private func transfer(for task: URLSessionTask) -> Transfer? {
        lock.lock()
        defer { lock.unlock() }
        return transfers[task.taskIdentifier]
    }

    private func fail(_ transfer: Transfer, _ error: Error, task: URLSessionTask) {
        transfer.failure = transfer.failure ?? error
        task.cancel()
    }

    // MARK: - URLSessionDataDelegate

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                           didReceive response: URLResponse,
                           completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let transfer = transfer(for: dataTask) else {
            completionHandler(.cancel)
            return
        }
        guard let http = response as? HTTPURLResponse else {
            transfer.failure = RedditClientError.invalidResponse
            completionHandler(.cancel)
            return
        }
        if !(200...299).contains(http.statusCode) {
            transfer.failure = http.statusCode == 404 ? RedditClientError.notFound : RedditClientError.httpStatus(http.statusCode)
        } else if !Self.isAcceptable(mimeType: http.mimeType, kind: transfer.kind) {
            transfer.failure = RedditClientError.forbidden(reason: "not an image or video")
        } else if http.expectedContentLength > Int64(transfer.maxBytes) {
            transfer.failure = RedditClientError.httpStatus(413)
        } else if FileManager.default.createFile(atPath: transfer.destination.path, contents: nil),
                  let file = try? FileHandle(forWritingTo: transfer.destination) {
            transfer.file = file
            completionHandler(.allow)
            return
        } else {
            transfer.failure = RedditClientError.transport("couldn't create a temporary file")
        }
        completionHandler(.cancel)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transfer = transfer(for: dataTask), transfer.failure == nil, let file = transfer.file else { return }
        transfer.written += data.count
        guard transfer.written <= transfer.maxBytes else {
            fail(transfer, RedditClientError.httpStatus(413), task: dataTask)
            return
        }
        file.write(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let transfer = transfers.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let transfer = transfer else { return }
        try? transfer.file?.close()
        if let failure = transfer.failure {
            try? FileManager.default.removeItem(at: transfer.destination)
            transfer.continuation.resume(throwing: failure)
        } else if let error = error {
            try? FileManager.default.removeItem(at: transfer.destination)
            if (error as? URLError)?.code == .cancelled {
                transfer.continuation.resume(throwing: CancellationError())
            } else {
                transfer.continuation.resume(throwing: RedditClientError.transport(error.localizedDescription))
            }
        } else if transfer.file == nil {
            transfer.continuation.resume(throwing: RedditClientError.invalidResponse)
        } else {
            transfer.continuation.resume(returning: transfer.destination)
        }
    }

    // MARK: - URLSessionTaskDelegate

    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        // Unknown tasks get the strictest rule.
        let kind = transfer(for: task)?.kind ?? .redditMedia
        if let url = request.url, Self.isAllowed(url, kind: kind) {
            completionHandler(request)
        } else {
            // Not following it ends the task with the redirect itself, which counts as a failure.
            completionHandler(nil)
        }
    }
}

/// The task behind one download, so a cancelled caller can stop it even before it starts.
private final class DownloadHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false

    func start(_ task: URLSessionDataTask) {
        lock.lock()
        self.task = task
        let cancelled = self.cancelled
        lock.unlock()
        if cancelled {
            task.cancel()
        } else {
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }
}
