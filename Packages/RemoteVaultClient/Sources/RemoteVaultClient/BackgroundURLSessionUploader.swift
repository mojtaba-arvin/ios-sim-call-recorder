import Foundation

/// Uses a named background URLSession on iOS so file-backed upload tasks can
/// continue while the app is suspended. Reconciliation remains server-receipt
/// based, so a relaunch never trusts an in-memory task callback as completion.
public final class BackgroundURLSessionUploader: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public static let shared = BackgroundURLSessionUploader(identifier: "com.mojtabaarvin.callrecorder.remote-vault.uploads")

    private let lock = NSLock()
    private var continuations: [Int: CheckedContinuation<HTTPURLResponse, Error>] = [:]
    private var backgroundEventsCompletion: (() -> Void)?
    private lazy var session: URLSession = {
        #if os(iOS)
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        #else
        let configuration = URLSessionConfiguration.default
        #endif
        configuration.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    private let identifier: String

    public init(identifier: String) {
        self.identifier = identifier
        super.init()
        _ = session
    }

    public func hasTask(idempotencyKey: String) async -> Bool {
        await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in
                let exists = tasks.contains {
                    $0.taskDescription == idempotencyKey && $0.state != .completed
                }
                continuation.resume(returning: exists)
            }
        }
    }

    public func cancelAllTasks() async {
        await cancelTasks(matchingPrefix: nil)
    }

    public func cancelTasks(matchingPrefix prefix: String?) async {
        await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in
                tasks.filter { task in
                    guard let prefix else { return true }
                    return task.taskDescription?.hasPrefix(prefix) == true
                }.forEach { $0.cancel() }
                continuation.resume()
            }
        }
    }

    public func upload(request: URLRequest, fromFile fileURL: URL) async throws -> HTTPURLResponse {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.uploadTask(with: request, fromFile: fileURL)
            task.taskDescription = request.value(forHTTPHeaderField: "Idempotency-Key")
            lock.lock()
            continuations[task.taskIdentifier] = continuation
            lock.unlock()
            task.resume()
        }
    }

    /// Forward UIApplicationDelegate's background-session relaunch callback here.
    public func handleEvents(completionHandler: @escaping () -> Void) {
        lock.lock()
        backgroundEventsCompletion = completionHandler
        lock.unlock()
        _ = session
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard VaultOriginPolicy.sameOrigin(task.originalRequest?.url, request.url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = continuations.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let continuation else { return }
        if let error {
            continuation.resume(throwing: error)
            return
        }
        guard let response = task.response as? HTTPURLResponse else {
            continuation.resume(throwing: RemoteVaultError.invalidResponse)
            return
        }
        guard (200..<300).contains(response.statusCode) else {
            continuation.resume(throwing: RemoteVaultError.httpStatus(response.statusCode))
            return
        }
        continuation.resume(returning: response)
    }

    #if os(iOS)
    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let completion = backgroundEventsCompletion
        backgroundEventsCompletion = nil
        lock.unlock()
        DispatchQueue.main.async { completion?() }
    }
    #endif
}
