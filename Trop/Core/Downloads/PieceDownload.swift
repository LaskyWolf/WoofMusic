//
//  PieceDownload.swift
//  Trop
//

import Foundation

/// Downloads a stream in 1 MB pieces, three at a time: YouTube can slow a request
/// for the whole file down to about playback speed.
enum PieceDownload {
    static let pieceBytes = 1024 * 1024
    private static let piecesAtOnce = 3
    private static let retries = 3

    /// `onProgress` gets the fraction done after each piece.
    static func fetch(
        _ url: URL, to file: URL, allowsCellular: Bool, onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }

        // The first piece also tells the file's length.
        let (first, total) = try await piece(of: url, at: 0, allowsCellular: allowsCellular)
        try handle.write(contentsOf: first)
        var done = first.count
        await onProgress(Double(done) / Double(total))

        try await withThrowingTaskGroup(of: (offset: Int, data: Data).self) { group in
            var waiting = offsets(after: done, total: total).makeIterator()
            func startNext() {
                guard let offset = waiting.next() else { return }
                group.addTask {
                    let data = try await piece(of: url, at: offset, allowsCellular: allowsCellular).data
                    // A short piece would leave a hole in the file.
                    guard data.count == min(pieceBytes, total - offset) else { throw URLError(.networkConnectionLost) }
                    return (offset, data)
                }
            }
            for _ in 0..<piecesAtOnce { startNext() }
            while let next = try await group.next() {
                startNext()
                try handle.seek(toOffset: UInt64(next.offset))
                try handle.write(contentsOf: next.data)
                done += next.data.count
                await onProgress(Double(done) / Double(total))
            }
        }
    }

    /// Where each piece after the first `done` bytes starts.
    static func offsets(after done: Int, total: Int) -> [Int] {
        Array(stride(from: done, to: total, by: pieceBytes))
    }

    /// The file's length in `bytes 0-1048575/3145728`.
    static func total(inContentRange header: String?) -> Int? {
        header?.split(separator: "/").last.flatMap { Int($0) }
    }

    private static func piece(of url: URL, at offset: Int, allowsCellular: Bool) async throws -> (data: Data, total: Int) {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("bytes=\(offset)-\(offset + pieceBytes - 1)", forHTTPHeaderField: "Range")
        request.allowsCellularAccess = allowsCellular
        let (data, response) = try await retrying(request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 206, !data.isEmpty,
              let total = Self.total(inContentRange: http.value(forHTTPHeaderField: "Content-Range")) else {
            throw URLError(.badServerResponse)
        }
        return (data, total)
    }

    /// Tries again after a dropped connection, such as when the app was in the background.
    private static func retrying(_ request: URLRequest) async throws -> (Data, URLResponse) {
        for attempt in 1...retries {
            do {
                return try await URLSession.shared.data(for: request)
            } catch let error as URLError where error.code != .cancelled {
                try await Task.sleep(for: .seconds(attempt))
            }
        }
        return try await URLSession.shared.data(for: request)
    }
}
