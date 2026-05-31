import Foundation
import Observation

/// Owns the device identity (pairing token) and HealthKit auth + sync. The token's
/// single owner: the only type that mints (`pair`) or clears (`unpair`/`clearToken`)
/// it. `AuthedAPI.onUnauthorized` is wired to `clearToken` at the composition root.
@MainActor
@Observable
final class SessionStore {
    private(set) var healthAuthorized = false
    private(set) var deviceToken: String?
    private(set) var lastSyncedAt: Date?

    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let health: HealthKitReading
    @ObservationIgnored private let pairing: PairingClient
    @ObservationIgnored private let appTz: TimeZone

    init(health: HealthKitReading = HKHealthKitClient(),
         pairing: PairingClient = PairingClient(baseURL: Config.apiBaseURL),
         keychain: KeychainStore = KeychainStore(),
         appTz: TimeZone = Config.appTimeZone) {
        self.health = health
        self.pairing = pairing
        self.keychain = keychain
        self.appTz = appTz
        self.deviceToken = keychain.load()
        self.lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
    }

    func requestHealthAuthorization() async throws {
        healthAuthorized = try await health.requestAuthorization()
    }

    func pair(code: String, deviceName: String) async throws {
        let token = try await pairing.pair(code: code, deviceName: deviceName)
        try keychain.save(token: token)
        deviceToken = token
    }

    func unpair() { clearToken() }

    /// Clears the persisted + in-memory token, routing the app back to PairingView
    /// (RootView gates on `deviceToken == nil`). Called manually (unpair) and on any
    /// 401 (`AuthedAPI.onUnauthorized`).
    func clearToken() {
        keychain.clear()
        deviceToken = nil
    }

    func syncNow() async throws {
        guard let token = deviceToken else { return }
        // The one intentional inline APIClient construction: SyncCoordinator's contract
        // is concrete, and feeding it from the token owner here avoids a composition-root
        // retain cycle (AuthedAPI already depends on this store).
        let api = APIClient(baseURL: Config.apiBaseURL, token: token)
        let coord = SyncCoordinator(health: health, api: api, appTz: appTz)
        do {
            try await coord.run()
            lastSyncedAt = UserDefaults.standard.object(forKey: "lastSyncedAt") as? Date
        } catch APIClientError.unauthorized {
            clearToken()
            throw APIClientError.unauthorized
        }
    }
}
