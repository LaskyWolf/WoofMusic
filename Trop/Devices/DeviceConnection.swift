//
//  DeviceConnection.swift
//  Trop
//

import Foundation

/// One WebSocket to Woof Cloud's relay, which can't read what it passes on.
/// Knows nothing about what the messages say; `Devices` does.
final class DeviceConnection: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    enum Event {
        case opened
        /// Something came: a message, or nil if it's the answer to a ping or can't be opened.
        case received(Data?)
        /// With the server's answer if it refused the connection, or the code it closed it with.
        case closed(code: Int?)
    }

    /// Delivered in order. Ends after `.closed`.
    let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let code: String
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private let lock = NSLock()
    private var isOpen = false
    private var isClosed = false

    private static let blobKey = "woofmusic.live"
    /// How long the server's reason has to come after an error.
    private static let reasonTime: TimeInterval = 1

    init(request: URLRequest, code: String) {
        (events, continuation) = AsyncStream.makeStream(of: Event.self)
        self.code = code
        super.init()
        // Keeps no cookies, and nothing on the phone's storage.
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        self.session = session
        self.task = task
        task.resume()
        receive()
    }

    func send(_ message: Data) {
        guard let box = try? SyncBox.seal(message, code: code, blobKey: Self.blobKey),
              let frame = try? JSONEncoder().encode(SealedData(box: box)) else { return }
        send(String(decoding: frame, as: UTF8.self))
    }

    func ping() {
        send("ping")
    }

    func close() {
        task?.cancel(with: .goingAway, reason: nil)
        finish(code: nil)
    }

    private func send(_ text: String) {
        task?.send(.string(text)) { [weak self] error in
            if error != nil { self?.finishSoon() }
        }
    }

    private func receive() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let frame):
                continuation.yield(.received(message(in: frame)))
                receive()
            case .failure:
                // `didCompleteWithError` has the server's answer to a connection that never opened.
                if hasOpened { finishSoon() }
            }
        }
    }

    private func message(in frame: URLSessionWebSocketTask.Message) -> Data? {
        guard case .string(let text) = frame,
              let sealed = try? JSONDecoder().decode(SealedData.self, from: Data(text.utf8)) else { return nil }
        return try? sealed.open(code: code, blobKey: Self.blobKey)
    }

    private var hasOpened: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isOpen
    }

    /// Nil until the server closes the connection.
    private var closeCode: Int? {
        guard let code = task?.closeCode, code != .invalid else { return nil }
        return code.rawValue
    }

    /// An error can come before `didCloseWith`, which has the reason.
    private func finishSoon() {
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.reasonTime) { [weak self] in
            guard let self else { return }
            finish(code: closeCode)
        }
    }

    private func finish(code: Int?) {
        lock.lock()
        let wasClosed = isClosed
        isClosed = true
        lock.unlock()
        guard !wasClosed else { return }
        continuation.yield(.closed(code: code))
        continuation.finish()
        session?.invalidateAndCancel()
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        lock.lock()
        isOpen = true
        lock.unlock()
        continuation.yield(.opened)
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        finish(code: closeCode.rawValue)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(code: hasOpened ? closeCode : (task.response as? HTTPURLResponse)?.statusCode)
    }

    /// Follows no redirects, so the code can't be sent on to another server.
    /// The completion-handler form, like `NoRedirects`.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
