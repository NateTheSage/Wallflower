import Foundation
import Combine
import RedditClient

/// Reads public Reddit content without an account. All requests go through `RedditClient`,
/// which looks after browser-style headers, pacing and back-off.
public class API {
    static public let shared = API()

    private let client: RedditClient
    private let decoder: JSONDecoder

    init(client: RedditClient = .shared) {
        self.client = client
        decoder = Self.makeDecoder()
    }

    /// The decoder settings Reddit's JSON needs, also used for saved posts read from disk.
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// Fetches and decodes `endpoint`. Only GET requests are made: anything that would change
    /// something on Reddit fails straight away without touching the network.
    ///
    /// `basicAuthUser`, `forceSignedOutURL` and `queryParamsAsBody` are accepted for existing
    /// callers and ignored: there is no signed-in mode any more.
    public func request<T: Decodable>(endpoint: Endpoint,
                                      basicAuthUser: String? = nil,
                                      forceSignedOutURL: Bool = false,
                                      httpMethod: String = "GET",
                                      isJSONEndpoint: Bool = true,
                                      queryParamsAsBody: Bool = false,
                                      params: [String: String]? = nil) -> AnyPublisher<T, NetworkError> {
        guard httpMethod == "GET" else {
            return Fail(error: NetworkError.readOnly).eraseToAnyPublisher()
        }
        let client = self.client
        let decoder = self.decoder
        let path = endpoint.path()
        let query = params ?? [:]
        // The request starts when someone subscribes. If they cancel (usually because the
        // screen that asked has gone), the request gives up its place in the client's schedule
        // and, if it is already under way, is stopped.
        return Deferred { () -> AnyPublisher<Data, NetworkError> in
            let running = RunningTask()
            return Future<Data, NetworkError> { promise in
                running.start {
                    do {
                        promise(.success(try await client.get(path: path, query: query, json: isJSONEndpoint)))
                    } catch is CancellationError {
                        // Nobody is listening any more.
                    } catch let error as RedditClientError {
                        promise(.failure(.client(error)))
                    } catch {
                        promise(.failure(.client(.transport(error.localizedDescription))))
                    }
                }
            }
            .handleEvents(receiveCancel: { running.cancel() })
            .eraseToAnyPublisher()
        }
        .decode(type: T.self, decoder: decoder)
        .mapError { error in
            if let networkError = error as? NetworkError {
                return networkError
            }
            print("----- BEGIN PARSING ERROR-----")
            print(error)
            print("----- END PARSING ERROR-----")
            return NetworkError.parseError(reason: error)
        }
        .eraseToAnyPublisher()
    }

    /// Kept for existing callers (voting, saving, subscribing). Browsing without an account
    /// cannot change anything on Reddit, so this answers with an error and sends nothing.
    public func POST(endpoint: Endpoint,
                     isJSONEndpoint: Bool = true,
                     params: [String: String]? = nil) -> AnyPublisher<NetworkResponse, Never> {
        Just(NetworkResponse(error: RedditError.processNetworkError(error: .readOnly)))
            .eraseToAnyPublisher()
    }
}

/// Holds the task behind one request so a cancelled subscription can cancel it, even if the
/// cancellation arrives before the task has started.
private final class RunningTask {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var cancelled = false

    func start(_ operation: @escaping () async -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return }
        task = Task { await operation() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }
}
