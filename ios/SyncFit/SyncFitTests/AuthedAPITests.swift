import XCTest
@testable import SyncFit

final class AuthedAPITests: XCTestCase {

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(StubURLProtocol.self)
        StubURLProtocol.handler = nil
    }
    override func tearDown() {
        URLProtocol.unregisterClass(StubURLProtocol.self)
        super.tearDown()
    }

    private func makeAPI(token: String? = "tok",
                         onUnauthorized: @escaping () -> Void = {}) -> AuthedAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return AuthedAPI(
            baseURL: URL(string: "http://test.local")!,
            tokenProvider: { token },
            onUnauthorized: onUnauthorized,
            session: URLSession(configuration: config))
    }

    func testGetPlanWeekDecodesOn200() async throws {
        var captured: URLRequest?
        StubURLProtocol.handler = { req in
            captured = req
            let body = #"{"days":[]}"#.data(using: .utf8)!
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let api = makeAPI()
        let week = try await api.getPlanWeek()
        XCTAssertEqual(week.days.count, 0)
        XCTAssertEqual(captured?.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertEqual(captured?.url?.path, "/api/plan/week")
    }

    func test401FiresOnUnauthorizedAndRethrows() async throws {
        var fired = false
        StubURLProtocol.handler = { req in
            (HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let api = makeAPI(onUnauthorized: { fired = true })
        do {
            _ = try await api.getPlanWeek()
            XCTFail("expected throw")
        } catch APIClientError.unauthorized {
            XCTAssertTrue(fired, "onUnauthorized must fire on 401")
        } catch {
            XCTFail("expected .unauthorized, got \(error)")
        }
    }

    func testMissingTokenFiresOnUnauthorized() async throws {
        var fired = false
        let api = makeAPI(token: nil, onUnauthorized: { fired = true })
        do {
            _ = try await api.getPlanWeek()
            XCTFail("expected throw")
        } catch APIClientError.unauthorized {
            XCTAssertTrue(fired)
        } catch {
            XCTFail("expected .unauthorized, got \(error)")
        }
    }
}
