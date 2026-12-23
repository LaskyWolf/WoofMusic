//
//  UploadControls.swift
//  Trop
//

import SwiftUI

/// Picks files to send to YouTube Music; a spinner while they go up. More can be added meanwhile.
struct UploadButton: View {
    private let uploads = UploadLibrary.shared

    var body: some View {
        Button {
            SongFilePicker.shared.show(types: UploadLibrary.types) { uploads.upload($0) }
        } label: {
            if uploads.waiting > 0 {
                ProgressView().accessibilityLabel("Uploading…")
            } else {
                Label("Upload", systemImage: "plus")
            }
        }
    }
}

/// Keeps the Uploaded page up to date and says what went wrong.
struct UploadsPage: ViewModifier {
    let isOn: Bool
    let reload: () async -> Void
    private let uploads = UploadLibrary.shared

    func body(content: Content) -> some View {
        content
            .task {
                guard isOn else { return }
                do {
                    try await uploads.refresh()
                } catch {
                    if !error.isCancellation { uploads.problem = error.localizedDescription }
                }
            }
            .onChange(of: uploads.revision) { _, _ in
                if isOn { Task { await reload() } }
            }
            .alert("Uploads", isPresented: Binding(
                get: { isOn && uploads.problem != nil },
                set: { if !$0 { uploads.problem = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(uploads.problem ?? "")
            }
    }
}

/// Library's way to the Uploaded page.
struct UploadsRow: View {
    @Environment(\.settingsStore) private var settings

    var body: some View {
        if AccountState.shared.isLoggedIn {
            NavigationLink(value: DetailRoute.autoPlaylist(.uploaded)) {
                HStack(spacing: 12) {
                    Image(systemName: "icloud.and.arrow.up.fill")
                        .foregroundStyle(settings.accentColor)
                        .frame(width: 32)
                    Text("Uploaded").font(.headline)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(ZoomPressStyle())
            .padding(.horizontal, DesignTokens.screenHPadding)
            .padding(.bottom, DesignTokens.sectionGap)
        }
    }
}
