import Foundation
import Observation

/// Owns the weekly plan: in-memory copy, fetch timestamp, fetch status, and the
/// on-disk cache. On 401 it clears its own state — `AuthedAPI.onUnauthorized` has
/// already cleared the token, which routes RootView back to PairingView.
@MainActor
@Observable
final class PlanStore {
    enum PlanFetchStatus: Equatable {
        case idle
        case loading
        case ok
        case stale(reason: String)
        case failed(reason: String)
    }

    private(set) var planWeek: PlanWeek?
    private(set) var planFetchedAt: Date?
    private(set) var planFetchStatus: PlanFetchStatus = .idle

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let cache: PlanCache
    @ObservationIgnored private let tokenProvider: () -> String?

    init(backend: Backend,
         cache: PlanCache = PlanCache(),
         tokenProvider: @escaping () -> String?) {
        self.backend = backend
        self.cache = cache
        self.tokenProvider = tokenProvider
        // Synchronous cache load so HomeView's first paint shows the last-known
        // plan with no flash.
        if let cached = cache.load() {
            planWeek = cached.week
            planFetchedAt = cached.fetchedAt
        }
    }

    func fetchPlan() async {
        guard tokenProvider() != nil else { return }
        planFetchStatus = .loading
        do {
            let week = try await backend.getPlanWeek()
            let at = Date()
            planWeek = week
            planFetchedAt = at
            planFetchStatus = .ok
            cache.save(week, fetchedAt: at)
        } catch APIClientError.unauthorized {
            clearForSignOut()
        } catch {
            let reason = Self.reasonString(from: error)
            planFetchStatus = planWeek != nil ? .stale(reason: reason) : .failed(reason: reason)
        }
    }

    func clearForSignOut() {
        cache.clear()
        planWeek = nil
        planFetchedAt = nil
        planFetchStatus = .idle
    }

    private static func reasonString(from error: Error) -> String {
        switch error {
        case APIClientError.transport(let m): return "no connection (\(m))"
        case APIClientError.decoding(let m):  return "couldn't read response (\(m))"
        case APIClientError.server(let code): return "server \(code)"
        case APIClientError.badRequest:        return "bad request"
        default: return String(describing: error)
        }
    }
}
