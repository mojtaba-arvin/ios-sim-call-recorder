import Foundation
import XCTest
@testable import GhifMobileClient

final class GhifHTTPTransportTests: XCTestCase {
    func testRedirectRejectorDoesNotForwardRedirectRequest() throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        let sourceURL = try XCTUnwrap(URL(string: "https://api.ghif.example/v1/auth/logout"))
        let redirectURL = try XCTUnwrap(URL(string: "https://redirect.example/collect"))
        let response = try XCTUnwrap(
            HTTPURLResponse(
                url: sourceURL,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": redirectURL.absoluteString]
            )
        )
        let task = session.dataTask(with: sourceURL)
        let proposedRedirect = URLRequest(url: redirectURL)
        var forwardedRequest: URLRequest? = proposedRedirect
        let rejector = GhifRedirectRejector()

        rejector.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: proposedRedirect,
            completionHandler: { forwardedRequest = $0 }
        )

        XCTAssertNil(forwardedRequest)
    }
}
