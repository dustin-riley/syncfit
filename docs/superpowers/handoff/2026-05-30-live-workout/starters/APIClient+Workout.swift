// ios/SyncFit/SyncFit/Net/APIClient+Workout.swift
//
// The one new network call for Live Workout: submit a completed session.
// Mirrors the existing APIClient methods (Bearer auth, async throws,
// status-code switch). PR detection is server-side; the 201 returns the
// authoritative PR list the summary reconciles against.

import Foundation

extension APIClient {
    /// POST /api/log — submit a finished workout. Returns the created id and
    /// the server's authoritative PR verdicts.
    func submitLog(_ log: WorkoutLog) async throws -> WorkoutLogResponse {
        let url = baseURL.appendingPathComponent("/api/log")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        req.httpBody = try encoder.encode(log)

        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw APIClientError.transport(error.localizedDescription)
        }
        guard let http = resp as? HTTPURLResponse else {
            throw APIClientError.transport("non-HTTP response")
        }
        switch http.statusCode {
        case 200, 201:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            do {
                return try decoder.decode(WorkoutLogResponse.self, from: data)
            } catch {
                throw APIClientError.decoding(error.localizedDescription)
            }
        case 401: throw APIClientError.unauthorized
        case 400: throw APIClientError.badRequest
        default:  throw APIClientError.server(http.statusCode)
        }
    }
}

// NOTE(consumer): `token` and `session` are currently `private` on APIClient.
// Either relax them to `internal`, or fold submitLog(_:) into APIClient.swift
// directly alongside healthSync/getPlanWeek. Kept as an extension here so the
// starter is a single droppable file.
