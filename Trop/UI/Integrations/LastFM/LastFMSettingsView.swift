//
//  LastFMSettingsView.swift
//  Trop
//
//  Created by 686udjie on 31/08/2026.
//

import SwiftUI

struct LastFMSettingsView: View {
    @State private var isLoggedIn = false
    @AppStorage(LastFMDefaults.usernameKey, store: ProfileStorage.defaults) private var username = ""
    @AppStorage(LastFMDefaults.scrobblingEnabledKey) private var scrobblingEnabled = false
    @AppStorage(LastFMDefaults.useNowPlayingKey) private var useNowPlaying = false
    @AppStorage(LastFMDefaults.useSendLikesKey) private var useSendLikes = false
    @AppStorage(LastFMDefaults.scrobbleMinDurationKey) private var minDuration = LastFMDefaults.defaultScrobbleMinDuration
    @AppStorage(LastFMDefaults.scrobbleDelayPercentKey)
    private var scrobbleDelayPercentStored: Double = Double(LastFMDefaults.defaultScrobbleDelayPercent)
    @AppStorage(LastFMDefaults.scrobbleDelaySecondsKey) private var scrobbleDelaySeconds = LastFMDefaults.defaultScrobbleDelaySeconds

    @State private var showWebView = false
    @State private var showMinDurationEditor = false
    @State private var showDelayPercentEditor = false
    @State private var showDelaySecondsEditor = false
    @State private var isBusy = false
    @State private var lastError: String?
    @State private var avatarURL: URL?
    @State private var avatarLoading = false

    var body: some View {
        List {
            // Login / Profile — top cell handles both states (mirrors Discord)
            Section("Account") {
                if isLoggedIn { loggedInRow } else { loggedOutRow }
            }
            optionsSection
            scrobbleSection
        }
        .navigationTitle("Last.fm")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showWebView) {
            LastFMAuthWebView { success in
                isBusy = false
                if success {
                    isLoggedIn = LastFMTokenStore.shared.retrieveSessionKey() != nil
                    username = LastFMTokenStore.shared.retrieveUsername() ?? ""
                    lastError = nil
                    Task { await fetchAvatar() }
                }
            }
        }
        .onChange(of: showWebView) { _, isPresented in
            if !isPresented {
                isBusy = false
            }
        }
        .modifier(editorPrompts)
        .onAppear {
            isLoggedIn = LastFMTokenStore.shared.retrieveSessionKey() != nil
            username = LastFMTokenStore.shared.retrieveUsername() ?? ""
        }
        .task {
            await fetchAvatar()
        }
        .onChange(of: username) { _, _ in
            Task { await fetchAvatar() }
        }
    }

    @ViewBuilder
    private var loggedInRow: some View {
        HStack(spacing: 14) {
            CachedAvatarView(url: avatarURL, size: 56)
                .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(username.isEmpty ? "Last.fm User" : username).font(.headline)
                Text(username.isEmpty ? "Connected to Last.fm" : "@\(username)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Logout", role: .destructive) {
                LastFMIntegration.shared.logout()
                isLoggedIn = false
                username = ""
                avatarURL = nil
                lastError = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)
        }
        .padding(.vertical, 4)

        if let err = lastError {
            Text(err).font(.footnote).foregroundStyle(.red)
        }
    }

    private var loggedOutRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Not logged in").font(.headline)
                Text("Connect to enable scrobbling").font(.caption).foregroundStyle(.secondary)
                if let err = lastError {
                    Text(err).font(.caption2).foregroundStyle(.red).lineLimit(2)
                } else if isBusy {
                    Text("Authorizing…").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if isBusy {
                ProgressView()
            } else {
                Button("Login") {
                    lastError = nil
                    isBusy = true
                    showWebView = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private var optionsSection: some View {
        Section {
            Toggle("Enable Scrobbling", isOn: $scrobblingEnabled)
                .disabled(!isLoggedIn)
            Toggle("Now Playing", isOn: $useNowPlaying)
                .disabled(!isLoggedIn || !scrobblingEnabled)
            Toggle("Sync Likes to Last.fm", isOn: $useSendLikes)
                .disabled(!isLoggedIn)
        } header: {
            Text("Options")
        } footer: {
            Text("Now Playing sends track.start when playback begins. Likes sync with track.love/unlove.")
        }
    }

    private var scrobbleSection: some View {
        Section {
            valueButton("Minimum Track Duration", value: DurationFormat.shortDuration(minDuration)) {
                showMinDurationEditor = true
            }
            valueButton("Scrobble Percent", value: "\(Int(scrobbleDelayPercent*100))%") {
                showDelayPercentEditor = true
            }
            valueButton("Scrobble Delay Limit", value: DurationFormat.shortDuration(scrobbleDelaySeconds)) {
                showDelaySecondsEditor = true
            }
        } header: {
            Text("Scrobble Configuration")
        } footer: {
            // swiftlint:disable:next line_length
            Text("""
                Scrobble after \(Int(scrobbleDelayPercent*100))% of track or \(DurationFormat.shortDuration(scrobbleDelaySeconds)), \
                whichever comes first. Tracks shorter than \(DurationFormat.shortDuration(minDuration)) are ignored.
                """)
        }
    }

    private func valueButton(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(value).foregroundStyle(.secondary)
            }
        }
        .disabled(!scrobblingEnabled)
    }

    /// The three number prompts behind the scrobble rows.
    private var editorPrompts: EditorPrompts {
        EditorPrompts(
            minDuration: $minDuration,
            delayPercent: $scrobbleDelayPercentStored,
            delaySeconds: $scrobbleDelaySeconds,
            showMinDuration: $showMinDurationEditor,
            showDelayPercent: $showDelayPercentEditor,
            showDelaySeconds: $showDelaySecondsEditor
        )
    }

    private var scrobbleDelayPercent: Double {
        scrobbleDelayPercentStored
    }

    private func avatarCacheKey(username: String) -> String {
        "lastfm.avatarURL.\(username.lowercased())"
    }

    private func fetchAvatar() async {
        guard isLoggedIn, !username.isEmpty else { return }
        if avatarURL == nil,
           let cached = UserDefaults.standard.string(forKey: avatarCacheKey(username: username)),
           let url = URL(string: cached) {
            avatarURL = url
        }
        if avatarLoading { return }
        avatarLoading = true
        defer { avatarLoading = false }
        if let url = await LastFMService.shared.fetchAvatarURL(username: username) {
            UserDefaults.standard.set(url.absoluteString, forKey: avatarCacheKey(username: username))
            await MainActor.run { self.avatarURL = url }
        }
    }
}

private struct EditorPrompts: ViewModifier {
    @Binding var minDuration: Int
    @Binding var delayPercent: Double
    @Binding var delaySeconds: Int
    @Binding var showMinDuration: Bool
    @Binding var showDelayPercent: Bool
    @Binding var showDelaySeconds: Bool

    func body(content: Content) -> some View {
        content
            .modifier(TextPromptAlert(
                title: "Minimum Duration",
                isPresented: $showMinDuration,
                message: Text("Tracks shorter than this will not be scrobbled (10–60s).")
            ) {
                TextField("Seconds", value: $minDuration, format: .number)
                    .keyboardType(.numberPad)
            })
            .modifier(TextPromptAlert(
                title: "Scrobble Percent",
                isPresented: $showDelayPercent,
                message: Text("Percentage of track to play before scrobbling.")
            ) {
                // Map percent 30–95 via integer 30...95
                let binding = Binding<Double>(
                    get: { delayPercent * 100 },
                    set: { delayPercent = $0 / 100 }
                )
                // Use custom view not possible in alert; fallback to text field
                TextField("Percent (30–95)", value: binding, format: .number)
                    .keyboardType(.numberPad)
            })
            .modifier(TextPromptAlert(
                title: "Scrobble Delay",
                isPresented: $showDelaySeconds,
                message: Text("Maximum delay before scrobbling (30–360s).")
            ) {
                TextField("Seconds", value: $delaySeconds, format: .number)
                    .keyboardType(.numberPad)
            })
    }
}
