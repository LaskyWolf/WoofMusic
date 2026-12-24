//
//  DetailStateContainer.swift
//  Trop
//
//  Created by 686udjie on 2/07/2026.
//

import SwiftUI

/// Centered spinner + message placeholder used while content loads.
struct LoadingStateView: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView()
            Text(message.localized)
                .font(.subheadline)
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}

/// An error state with a button to try again.
struct RetryStateView: View {
    let title: String
    let message: String
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            PupLabel(title: title, page: .error)
        } description: {
            Text(message.localized)
        } actions: {
            Button("Try Again") { Task { await retry() } }
                .buttonStyle(.bordered)
        }
    }
}

/// The scrolling page with its loading / error / empty / content states,
/// shared by the detail screens.
/// `noun` derives the error copy ("Couldn't load album", "No album data",
/// "Could not parse album details").
/// With `isList` the content goes in a `List`, so its rows can be dragged.
struct DetailStateContainer<Data, Content: View>: View {
    var isLoading: Bool
    var error: Error?
    var data: Data?
    var noun: String
    var isList = false
    var retry: () async -> Void
    @ViewBuilder var content: (Data) -> Content

    var body: some View {
        if isList, !isLoading, error == nil, let data {
            List { content(data) }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 1)
                .miniPlayerTracksScroll()
        } else {
            scrollingPage
        }
    }

    private var scrollingPage: some View {
        ScrollView {
            if isLoading {
                LoadingStateView("Loading…")
                    .containerRelativeFrame(.vertical)
            } else if let error = error {
                RetryStateView(
                    title: "Couldn't load \(noun)",
                    message: error.localizedDescription,
                    retry: retry
                )
                .containerRelativeFrame(.vertical)
            } else if let data = data {
                content(data)
            } else {
                RetryStateView(
                    title: "No \(noun) data",
                    message: "Could not parse \(noun) details",
                    retry: retry
                )
                .containerRelativeFrame(.vertical)
            }
        }
        .scrollDisabled(isLoading || error != nil || data == nil)
        .miniPlayerTracksScroll()
    }
}

/// The line a detail page shows when it has nothing to list.
struct DetailEmptyLabel: View {
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Spacer().frame(height: 40)
            Text(text.localized)
                .font(.subheadline)
                .pageInk(soft: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }
}
