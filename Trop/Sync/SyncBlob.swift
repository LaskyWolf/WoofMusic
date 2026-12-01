//
//  SyncBlob.swift
//  Trop
//

import Foundation

/// Data sealed with the sync code, as Woof Cloud keeps and relays it.
struct SealedData: Codable {
    var v = 1
    let box: String

    func open(code: String, blobKey: String) throws -> Data {
        guard v == 1 else { throw SyncError.needsUpdate }
        guard let data = try? SyncBox.open(box, code: code, blobKey: blobKey) else { throw SyncError.unreadable }
        return data
    }
}

/// Saves a blob on Woof Cloud. Nothing replaces a blob that can't be opened: a newer app may have written it.
enum SyncBlob {
    /// The first one, and 3 more if other devices save at the same moment.
    private static let uploads = 4

    private struct Upload: Encodable {
        let data: SealedData
        let baseVersion: Int
    }

    private struct Blob: Decodable {
        let data: SealedData
        let version: Int
    }

    private struct Uploaded: Decodable {
        let version: Int
    }

    private struct Conflict: Decodable {
        /// Nil if the data was deleted.
        let current: Blob?
    }

    /// Merges this iPhone's data into a blob, and returns the result with the blob's version.
    /// `merge` gets what the blob holds, or nil without one. Its `save` is nil when the blob already holds the result.
    /// `exists` is false when the account's list doesn't have the blob. `isCurrent` is asked again before every upload.
    /// `known` is what the blob last held, so it isn't read again. If it has changed since, the upload finds out.
    static func update<Merged>(
        _ key: String, code: String, exists: Bool = true, known: (content: Data?, version: Int)? = nil,
        isCurrent: @MainActor @Sendable () -> Bool, merge: (Data?) throws -> (merged: Merged, save: Data?)
    ) async throws -> (merged: Merged, version: Int) {
        let path = "blobs/\(key)"
        var content = known?.content
        var version = known?.version ?? 0
        if known == nil, exists {
            let answer = try await SyncAccount.shared.send(path, code: code, accepting: [404])
            if answer.status != 404 {
                let blob = try JSONDecoder().decode(Blob.self, from: answer.data)
                content = try blob.data.open(code: code, blobKey: key)
                version = blob.version
            }
        }
        for upload in 0...uploads {
            let result = try merge(content)
            guard let save = result.save else { return (result.merged, version) }
            guard upload < uploads else { break }
            let sealed = SealedData(box: try SyncBox.seal(save, code: code, blobKey: key))
            let body = try JSONEncoder().encode(Upload(data: sealed, baseVersion: version))
            try Task.checkCancellation()
            guard await isCurrent() else { throw CancellationError() }
            let answer = try await SyncAccount.shared.send(path, method: "PUT", code: code, body: body, accepting: [409])
            if answer.status != 409 {
                return (result.merged, try JSONDecoder().decode(Uploaded.self, from: answer.data).version)
            }
            // Another device was faster.
            let current = try JSONDecoder().decode(Conflict.self, from: answer.data).current
            content = try current?.data.open(code: code, blobKey: key)
            version = current?.version ?? 0
        }
        throw SyncError.busy
    }
}
