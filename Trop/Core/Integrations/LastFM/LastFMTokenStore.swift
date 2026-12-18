//
//  LastFMTokenStore.swift
//  Trop
//
//  Created by 686udjie on 31/08/2026.
//

import Foundation

final class LastFMTokenStore: @unchecked Sendable {
    static let shared = LastFMTokenStore()

    private let store = SecureStore(service: "com.trop.lastfm.token")
    private let sessionKeyAccount = "sessionKey"
    private let usernameAccount = "username"
    private let subscriberAccount = "subscriber"

    // Serial: reads also write the cache.
    private let queue = DispatchQueue(label: "com.trop.LastFMTokenStore")

    /// "" caches a missing value, so a logged-out check skips the Keychain.
    private var cachedSessionKey: String?
    private var cachedUsername: String?

    private init() {
        if let legacy = UserDefaults.standard.string(forKey: LastFMDefaults.sessionKeyKey), !legacy.isEmpty {
            cachedSessionKey = legacy
            do {
                try saveString(legacy, for: sessionKeyAccount)
                // Delete the plain copy only once the Keychain holds it.
                UserDefaults.standard.removeObject(forKey: LastFMDefaults.sessionKeyKey)
            } catch {
                Log.lastfm.error("Could not migrate Last.fm session to Keychain; will retry on next launch")
            }
        }
    }

    // Credentials are read only from memory or Keychain.
    func retrieveSessionKey() -> String? {
        queue.sync {
            if let cached = cachedSessionKey { return cached.isEmpty ? nil : cached }
            let val: String? = loadString(for: sessionKeyAccount)
            cachedSessionKey = val ?? ""
            return val
        }
    }

    func retrieveUsername() -> String? {
        queue.sync {
            if let cached = cachedUsername { return cached.isEmpty ? nil : cached }
            if let fromDefaults = ProfileStorage.defaults.string(forKey: LastFMDefaults.usernameKey),
               !fromDefaults.isEmpty {
                cachedUsername = fromDefaults
                return fromDefaults
            }
            let val: String? = loadString(for: usernameAccount)
            cachedUsername = val ?? ""
            return val
        }
    }

    func store(sessionKey: String, username: String) throws {
        try queue.sync(flags: .barrier) {
            try saveString(sessionKey, for: sessionKeyAccount)
            self.cachedSessionKey = sessionKey
            self.cachedUsername = username
            UserDefaults.standard.removeObject(forKey: LastFMDefaults.sessionKeyKey)
            ProfileStorage.defaults.set(username, forKey: LastFMDefaults.usernameKey)
        }
    }

    func clear() {
        queue.sync(flags: .barrier) {
            delete(for: sessionKeyAccount)
            delete(for: usernameAccount)
            delete(for: subscriberAccount)
            // "", not nil: a failed Keychain delete must not log back in on the next read.
            cachedSessionKey = ""
            cachedUsername = ""
            UserDefaults.standard.removeObject(forKey: LastFMDefaults.sessionKeyKey)
            ProfileStorage.defaults.removeObject(forKey: LastFMDefaults.usernameKey)
        }
    }

    /// Each profile links its own Last.fm account.
    func reloadForActiveProfile() {
        queue.sync(flags: .barrier) {
            cachedSessionKey = nil
            cachedUsername = nil
        }
    }

    // MARK: - Keychain primitives

    private func saveString(_ value: String, for key: String) throws {
        try store.save(Data(value.utf8), for: ProfileStorage.scoped(key))
    }

    private func loadString(for key: String) -> String? {
        guard let data = try? store.load(for: ProfileStorage.scoped(key)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func delete(for key: String) {
        try? store.delete(for: ProfileStorage.scoped(key))
    }
}
