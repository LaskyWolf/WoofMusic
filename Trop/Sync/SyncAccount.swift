//
//  SyncAccount.swift
//  Trop
//

import Foundation
import Observation

enum SyncError: LocalizedError {
    case badCode, unknownCode, noAnswer, keychain, tooLarge, busy, unreadable, needsUpdate, storage

    var errorDescription: String? {
        switch self {
        case .badCode: "A sync code has 16 letters and numbers. Check it and try again."
        case .unknownCode: "Woof Cloud doesn’t know this code. Check it and try again."
        case .noAnswer: "Woof Cloud didn’t answer. Check your internet connection, then try again."
        case .keychain: "Woof Music couldn’t use this iPhone’s Keychain. Restart your iPhone, then try again."
        case .tooLarge: "Your synced data is too big for Woof Cloud. It’s still on this iPhone."
        case .busy: "Another device kept syncing at the same time. Try again in a minute."
        case .unreadable: "Woof Music couldn’t read your synced data, so it left it alone. Update it on all your devices, then try again."
        case .needsUpdate: "A newer Woof Music saved your synced data. Update this one, then try again."
        case .storage: "Woof Music couldn’t save your plays on this iPhone. Make sure it has free space, then try again."
        }
    }
}

/// The person's sync code. It's the only key to their Woof Cloud account, so it works like a password:
/// it lives in the Keychain, goes only to Woof Cloud, and never into an address, a log or Diagnostics.
@MainActor
@Observable
final class SyncAccount {
    static let shared = SyncAccount()

    /// Written as XXXX-XXXX-XXXX-XXXX.
    private(set) var code: String?
    /// Woof Cloud doesn't know the code any more, so what was synced with it is gone.
    private(set) var isLost = false

    @ObservationIgnored private var making: Task<String, Error>?
    /// A new code the Keychain refused. Trying again saves this one instead of making another account.
    @ObservationIgnored private var unsaved: String?

    private static let store = SecureStore(service: "com.trop.woofcloud.sync")
    private static let codeKey = "code"
    private static let server = URL(string: "https://woof-cloud.wolflasky.workers.dev/api/sync")!
    private static let liveServer = URL(string: "wss://woof-cloud.wolflasky.workers.dev/api/sync/live/woofmusic")!
    /// Keeps no cookies, and nothing on the phone's storage: one answer holds the code.
    /// It follows no redirects, so the code can't be sent on to another server.
    private static let network = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    private static let timeout: TimeInterval = 15
    /// It can also end an open connection that's silent this long, so it's longer than the time between two pings.
    private static let liveTimeout: TimeInterval = 75

    private struct NewAccount: Decodable {
        let code: String
    }

    private init() {
        reload()
    }

    /// The Keychain can't be read before the iPhone's first unlock, and iOS can open the app before that.
    func reload() {
        if code == nil { code = try? Self.savedCode() }
    }

    /// The saved code, or a new one from Woof Cloud if there's none or it's lost. Every request makes an account there,
    /// so a second call waits for the first, and closing the page doesn't stop it.
    func makeCode() async throws {
        if let making {
            _ = try await making.value
            return
        }
        let task = Task { try await makeAndSave() }
        making = task
        defer { making = nil }
        _ = try await task.value
    }

    private func makeAndSave() async throws -> String {
        // Asks the Keychain again: if it can't be read, a new code must not replace one that may be in it.
        // Only a lost code can be replaced.
        let lost = isLost ? code : nil
        if let saved = try Self.savedCode(), saved != lost {
            code = saved
            return saved
        }
        if unsaved == nil {
            let data = try await send("accounts", method: "POST").data
            guard let answer = try? JSONDecoder().decode(NewAccount.self, from: data),
                  let new = SyncCode.normalized(answer.code) else { throw SyncError.noAnswer }
            unsaved = new
        }
        // Someone who went back may have entered their own code while this one was being made.
        if let code, code != lost { return code }
        guard let new = unsaved else { throw SyncError.noAnswer }
        try save(new)
        unsaved = nil
        return new
    }

    /// Keeps a typed code, but only once Woof Cloud says it exists.
    func use(_ typed: String) async throws {
        guard let typedCode = SyncCode.normalized(typed) else { throw SyncError.badCode }
        _ = try await send("blobs", code: typedCode)
        try save(typedCode)
    }

    /// Syncing finds out. The answer may be about a code that's been replaced since.
    func markLost(_ isLost: Bool, code: String) {
        if code == self.code { self.isLost = isLost }
    }

    private func save(_ new: String) throws {
        do {
            try Self.store.save(Data(new.utf8), for: Self.codeKey)
        } catch {
            // The failed save has already removed the old code from the Keychain.
            if let code { try? Self.store.save(Data(code.utf8), for: Self.codeKey) }
            throw SyncError.keychain
        }
        code = new
        isLost = false
    }

    private static func savedCode() throws -> String? {
        do {
            return String(decoding: try store.load(for: codeKey), as: UTF8.self)
        } catch SecureStoreError.notFound {
            return nil
        } catch {
            throw SyncError.keychain
        }
    }

    /// Opens the connection between the devices. Its session must follow no redirects either.
    /// Woof Cloud closes the older connection with the same `deviceId`.
    static func liveRequest(code: String, deviceId: String) -> URLRequest {
        var request = URLRequest(url: liveServer)
        request.timeoutInterval = liveTimeout
        request.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization")
        request.setValue(deviceId, forHTTPHeaderField: "Woof-Device")
        return request
    }

    /// Throws for every status that isn't a success or in `accepted`.
    func send(
        _ path: String, method: String = "GET", code: String? = nil, body: Data? = nil, accepting accepted: Set<Int> = []
    ) async throws -> (data: Data, status: Int) {
        var request = URLRequest(url: Self.server.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = Self.timeout
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let code { request.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await Self.network.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { throw SyncError.noAnswer }
        if (200..<300).contains(status) || accepted.contains(status) { return (data, status) }
        switch status {
        case 401: throw SyncError.unknownCode
        case 413: throw SyncError.tooLarge
        default: throw SyncError.noAnswer
        }
    }
}
