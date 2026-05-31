import XCTest
@testable import SyncFit

@MainActor
final class SessionStoreTests: XCTestCase {

    private func makeKeychain() -> KeychainStore {
        KeychainStore(service: "com.dustinriley.syncfit.tests.\(UUID().uuidString)")
    }

    func testInitLoadsExistingTokenFromKeychain() {
        let kc = makeKeychain()
        try? kc.save(token: "existing")
        let store = SessionStore(health: FakeHealth(samples: []),
                                 keychain: kc)
        XCTAssertEqual(store.deviceToken, "existing")
    }

    func testRequestHealthAuthorizationUpdatesFlag() async throws {
        let store = SessionStore(health: FakeHealth(samples: []), keychain: makeKeychain())
        XCTAssertFalse(store.healthAuthorized)
        try await store.requestHealthAuthorization()
        XCTAssertTrue(store.healthAuthorized)
    }

    func testClearTokenClearsKeychainAndMemory() {
        let kc = makeKeychain()
        try? kc.save(token: "to-clear")
        let store = SessionStore(health: FakeHealth(samples: []), keychain: kc)
        XCTAssertEqual(store.deviceToken, "to-clear")
        store.clearToken()
        XCTAssertNil(store.deviceToken)
        XCTAssertNil(kc.load())
    }

    func testUnpairClearsToken() {
        let kc = makeKeychain()
        try? kc.save(token: "to-clear")
        let store = SessionStore(health: FakeHealth(samples: []), keychain: kc)
        store.unpair()
        XCTAssertNil(store.deviceToken)
        XCTAssertNil(kc.load())
    }
}
