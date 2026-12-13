import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum GhifHTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case delete = "DELETE"
}

public struct GhifHTTPRequest: Sendable {
    public let method: GhifHTTPMethod
    public let url: URL
    public let headers: [String: String]
    public let body: Data?

    public init(method: GhifHTTPMethod, url: URL, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

public struct GhifHTTPResponse: Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = Dictionary(
            headers.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

public protocol GhifHTTPTransport: Sendable {
    func send(_ request: GhifHTTPRequest) async throws -> GhifHTTPResponse
}

public enum GhifHTTPTransportError: Error, Equatable {
    case nonHTTPResponse
}

#if canImport(FoundationNetworking)
private final class GhifRedirectRejector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
#else
private final class GhifRedirectRejector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
#endif

/// Production transport. Uses an ephemeral, non-caching session and rejects
/// redirects so OTP codes, bearer tokens and one-time refresh tokens cannot be
/// forwarded to a redirected endpoint. It never logs request/response contents.
public final class URLSessionGhifHTTPTransport: GhifHTTPTransport, @unchecked Sendable {
    private let session: URLSession
    // URLSession does not retain its delegate; keep it alive for the session lifetime.
    private let redirectRejector: GhifRedirectRejector
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 20) {
        self.timeout = max(1, min(timeout, 60))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let delegate = GhifRedirectRejector()
        self.redirectRejector = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func send(_ request: GhifHTTPRequest) async throws -> GhifHTTPResponse {
        var urlRequest = URLRequest(
            url: request.url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: timeout
        )
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.allHTTPHeaderFields = request.headers
        urlRequest.httpBody = request.body

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GhifHTTPTransportError.nonHTTPResponse
        }

        var headers: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            guard let key = key as? String else { continue }
            headers[key.lowercased()] = String(describing: value)
        }
        return GhifHTTPResponse(
            statusCode: httpResponse.statusCode,
            headers: headers,
            body: data
        )
    }
}
