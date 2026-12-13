//
//  NoRedirects.swift
//  Trop
//

import Foundation

/// Answers with the redirect itself instead of following it.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    // The completion-handler form: Swift 6.3's compiler crashes building the async one.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
