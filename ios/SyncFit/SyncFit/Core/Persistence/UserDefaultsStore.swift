import Foundation

/// The narrow slice of `UserDefaults` that the on-disk caches depend on, so they
/// can be unit-tested against an in-memory double. `UserDefaults` conforms as-is.
protocol UserDefaultsStore {
    func data(forKey key: String) -> Data?
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: UserDefaultsStore {}
