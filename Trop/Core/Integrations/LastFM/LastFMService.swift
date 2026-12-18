//
//  LastFMService.swift
//  Trop
//
//  Created by 686udjie on 31/08/2026.
//

import Foundation
import CryptoKit

struct LastFMSession: Decodable {
    let name: String
    let key: String
}

struct LastFMAuthResponse: Decodable {
    let session: LastFMSession
}

struct LastFMTokenResponse: Decodable {
    let token: String
}

struct LastFMErrorResponse: Decodable {
    let error: Int
    let message: String
}

private struct EmptyResponse: Decodable {}

enum LastFMError: Error, LocalizedError {
    case notConfigured
    case network(Error)
    case http(Int, String)
    case api(Int, String)
    case missingSession
    case unauthorizedToken
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Last.fm API keys not configured"
        case .network(let e): return e.localizedDescription
        case .http(let code, let body): return "HTTP \(code): \(body)"
        case .api(let code, let msg): return "Last.fm error \(code): \(msg)"
        case .missingSession: return "Missing session key"
        case .unauthorizedToken: return "Token not yet authorized — please approve on Last.fm and tap Done"
        case .invalidResponse: return "Invalid response"
        }
    }
}

/// Handles signing and network calls to Last.fm.
final class LastFMService: @unchecked Sendable {
    static let shared = LastFMService()
    private init() {}

    // MARK: - Signature

    private func apiSig(params: [String: String], secret: String) -> String {
        let sorted = params.sorted { $0.key < $1.key }
        let concatenated = sorted.map { $0.key + $0.value }.joined() + secret
        let digest = Insecure.MD5.hash(data: Data(concatenated.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func formBody(params: [String: String], secret: String) -> Data? {
        var all = params
        let sig = apiSig(params: all, secret: secret)
        all["api_sig"] = sig
        all["format"] = "json"
        var comps = URLComponents()
        comps.queryItems = all.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps.percentEncodedQuery?.data(using: .utf8)
    }

    private func makeRequest(params: [String: String]) throws -> URLRequest {
        guard LastFMDefaults.isConfigured else { throw LastFMError.notConfigured }
        guard let url = URL(string: LastFMDefaults.baseUrl) else { throw LastFMError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Trop/1.0 (https://github.com/686udjie/Trop)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        guard let body = formBody(params: params, secret: LastFMDefaults.secret) else {
            throw LastFMError.invalidResponse
        }
        req.httpBody = body
        return req
    }

    private func perform<T: Decodable>(_ params: [String: String], decode: T.Type) async throws -> T {
        let method = params["method"] ?? "?"
        Log.lastfm.debug("LastFM \(method) params=\(Self.redactedParams(params))")
        let req = try makeRequest(params: params)
        let data: Data
        let httpResponse: HTTPURLResponse
        do {
            (data, httpResponse) = try await HttpClient.data(for: req)
        } catch {
            // Usually offline.
            if !error.isCancellation {
                Log.lastfm.notice("LastFM \(method) transport error: \(error.localizedDescription)")
            }
            throw LastFMError.network(error)
        }
        let status = httpResponse.statusCode

        // Check for API error embedded in 200 response
        if let errorObj = try? JSONDecoder().decode(LastFMErrorResponse.self, from: data), errorObj.error != 0 {
            // Distinguish unauthorized token (14) for webview flow
            if errorObj.error == 14 {
                throw LastFMError.unauthorizedToken
            }
            Log.lastfm.error("LastFM \(method) apiError=\(errorObj.error) msg=\(errorObj.message)")
            throw LastFMError.api(errorObj.error, errorObj.message)
        }

        if !(200...299).contains(status) {
            Log.lastfm.error("LastFM \(method) http=\(status)")
            throw LastFMError.http(status, "Response body omitted")
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            Log.lastfm.error("LastFM \(method) response could not be decoded")
            throw LastFMError.network(error)
        }
    }

    private static let sensitiveParamKeys: Set<String> = ["password", "token", "sk", "api_sig"]

    private static func redactedParams(_ params: [String: String]) -> String {
        params.keys.sorted().map { key in
            sensitiveParamKeys.contains(key) ? "\(key)=<redacted>" : "\(key)=\(params[key] ?? "")"
        }.joined(separator: "&")
    }

    // MARK: - Public API

    func getToken() async throws -> String {
        let params: [String: String] = [
            "method": "auth.getToken",
            "api_key": LastFMDefaults.apiKey
        ]
        let resp: LastFMTokenResponse = try await perform(params, decode: LastFMTokenResponse.self)
        return resp.token
    }

    func getSession(token: String) async throws -> LastFMAuthResponse {
        let params: [String: String] = [
            "method": "auth.getSession",
            "api_key": LastFMDefaults.apiKey,
            "token": token
        ]
        return try await perform(params, decode: LastFMAuthResponse.self)
    }

    /// Exchanges an approved token for a session and saves it. Throws
    /// `LastFMError.unauthorizedToken` while the user hasn't approved yet.
    func completeSignIn(token: String) async throws {
        let auth = try await getSession(token: token)
        try LastFMTokenStore.shared.store(sessionKey: auth.session.key, username: auth.session.name)
    }

    func updateNowPlaying(artist: String, track: String, album: String?, trackNumber: Int?, duration: Int?) async throws {
        guard let sk = LastFMTokenStore.shared.retrieveSessionKey(), !sk.isEmpty else {
            throw LastFMError.missingSession
        }
        var extra: [String: String] = [
            "artist": artist,
            "track": track,
            "sk": sk
        ]
        if let album, !album.isEmpty { extra["album"] = album }
        if let n = trackNumber { extra["trackNumber"] = String(n) }
        if let d = duration { extra["duration"] = String(d) }
        var params: [String: String] = [
            "method": "track.updateNowPlaying",
            "api_key": LastFMDefaults.apiKey
        ]
        for (k, v) in extra { params[k] = v }
        _ = try await perform(params, decode: EmptyResponse.self)
    }

    // swiftlint:disable:next function_parameter_count
    func scrobble(artist: String, track: String, timestamp: Int64, album: String?, trackNumber: Int?, duration: Int?) async throws {
        guard let sk = LastFMTokenStore.shared.retrieveSessionKey(), !sk.isEmpty else {
            throw LastFMError.missingSession
        }
        var params: [String: String] = [
            "method": "track.scrobble",
            "api_key": LastFMDefaults.apiKey,
            "sk": sk,
            "artist[0]": artist,
            "track[0]": track,
            "timestamp[0]": String(timestamp)
        ]
        if let album, !album.isEmpty { params["album[0]"] = album }
        if let n = trackNumber { params["trackNumber[0]"] = String(n) }
        if let d = duration { params["duration[0]"] = String(d) }
        _ = try await perform(params, decode: EmptyResponse.self)
    }

    func setLoveStatus(artist: String, track: String, love: Bool) async throws {
        guard let sk = LastFMTokenStore.shared.retrieveSessionKey(), !sk.isEmpty else {
            throw LastFMError.missingSession
        }
        let method = love ? "track.love" : "track.unlove"
        let params: [String: String] = [
            "method": method,
            "api_key": LastFMDefaults.apiKey,
            "sk": sk,
            "artist": artist,
            "track": track
        ]
        _ = try await perform(params, decode: EmptyResponse.self)
    }

    // MARK: - Avatar

    struct UserGetInfoResponse: Decodable {
        let user: LastFMUserDetail
    }

    struct LastFMUserDetail: Decodable {
        let image: [LastFMImage]?
    }

    struct LastFMImage: Decodable {
        let size: String?
        // swiftlint:disable:next identifier_name
        let text: String?
        enum CodingKeys: String, CodingKey {
            case size
            case text = "#text"
        }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer(),
               let value = try? single.decode(String.self) {
                size = nil
                text = value
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = try container.decodeIfPresent(String.self, forKey: .size)
            text = try container.decodeIfPresent(String.self, forKey: .text)
        }
    }

    /// Fetches avatar URL via `user.getInfo` (no signature needed). Mirrors Discord's avatar fetch.
    func fetchAvatarURL(username: String) async -> URL? {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Log.lastfm.warning("fetchAvatarURL: empty username")
            return nil
        }
        guard LastFMDefaults.isConfigured else {
            Log.lastfm.warning("fetchAvatarURL: API keys not configured")
            return nil
        }
        guard let req = Self.userInfoRequest(user: trimmed) else { return nil }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            return try Self.avatarURL(data: data, response: resp, user: trimmed)
        } catch {
            // Optional data, usually missing because the device is offline.
            if !error.isCancellation { Log.lastfm.notice("fetchAvatarURL failed: \(error.localizedDescription)") }
            return nil
        }
    }

    /// The unsigned `user.getInfo` request for one user.
    private static func userInfoRequest(user: String) -> URLRequest? {
        var comps = URLComponents(string: LastFMDefaults.baseUrl)
        comps?.queryItems = [
            URLQueryItem(name: "method", value: "user.getInfo"),
            URLQueryItem(name: "user", value: user),
            URLQueryItem(name: "api_key", value: LastFMDefaults.apiKey),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Trop/1.0 (https://github.com/686udjie/Trop)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        return req
    }

    /// Reads the avatar from a `user.getInfo` reply. Nil, logged, on an HTTP
    /// or API error or when the profile has no usable image.
    private static func avatarURL(data: Data, response: URLResponse, user: String) throws -> URL? {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            Log.lastfm.warning("fetchAvatarURL: http=\(status) user=\(user)")
            return nil
        }
        if let err = try? JSONDecoder().decode(LastFMErrorResponse.self, from: data), err.error != 0 {
            Log.lastfm.warning("fetchAvatarURL: apiError=\(err.error) msg=\(err.message)")
            return nil
        }
        let decoded = try JSONDecoder().decode(UserGetInfoResponse.self, from: data)
        if let url = bestAvatarURL(decoded.user.image ?? []) { return url }
        Log.lastfm.debug("fetchAvatarURL: no image for user=\(user)")
        return nil
    }

    /// The largest size first; each size tries only its first non-empty image.
    /// Then any non-empty image, whatever its size.
    private static func bestAvatarURL(_ images: [LastFMImage]) -> URL? {
        for size in ["extralarge", "large", "medium", "small"] {
            if let match = images.first(where: { $0.size == size && !($0.text ?? "").isEmpty }),
               let url = validAvatarURL(match.text) { return url }
        }
        return images.first(where: { !($0.text ?? "").isEmpty }).flatMap { validAvatarURL($0.text) }
    }

    private static func validAvatarURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host != nil else { return nil }
        // Last.fm still returns http URLs in some profiles; the CDN supports
        // HTTPS and ATS otherwise prevents the image request on iOS.
        components.scheme = "https"
        return components.url
    }
}
