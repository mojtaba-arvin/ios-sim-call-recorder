import Foundation
import XCTest
@testable import GhifMobileClient

private final class RedirectURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recordedURLs: [URL] = []

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        recordedURLs = []
    }

    static var requests: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let sourceURL = request.url,
              let redirectURL = URL(string: "https://redirect.example/collect"),
              let response = HTTPURLResponse(
                url: sourceURL,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": redirectURL.absoluteString]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        Self.lock.lock()
        Self.recordedURLs.append(sourceURL)
        Self.lock.unlock()

        client?.urlProtocol(
            self,
            wasRedirectedTo: URLRequest(url: redirectURL),
            redirectResponse: response
        )
    }

    override func stopLoading() {}
}

final class GhifHTTPTransportTests: XCTestCase {
    func testProductionTransportRejectsRedirectsBeforeForwardingCredentials() async throws {
        RedirectURLProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectURLProtocol.self]
        let transport = URLSessionGhifHTTPTransport(configuration: configuration)
        let originalURL = try XCTUnwrap(URL(string: "https://api.ghif.example/v1/auth/logout"))

        let response = try await transport.send(
            GhifHTTPRequest(
                method: .post,
                url: originalURL,
                headers: ["Authorization": "Bearer do-not-forward"],
                body: Data("sensitive-request-body".utf8)
            )
        )

        XCTAssertEqual(response.statusCode, 302)
        XCTAssertEqual(RedirectURLProtocol.requests, [originalURL])
    }
}
