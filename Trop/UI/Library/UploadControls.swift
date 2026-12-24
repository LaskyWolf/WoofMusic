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
                    .foregroundStyle(.tint)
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

/// The Downloads menu: add files to this iPhone, or upload them to YouTube Music.
struct SongFilesMenuItems: View {
    var body: some View {
        AddSongFilesButton()
        if AccountState.shared.isLoggedIn {
            Section {
                if !Connectivity.shared.isOffline {
                    Button("Upload to YouTube Music…", systemImage: "icloud.and.arrow.up") {
                        SongFilePicker.shared.show(types: UploadLibrary.types) { files in
                            UploadLibrary.shared.upload(files)
                            // That page shows the progress and any error.
                            openUploads()
                        }
                    }
                }
                Button("Uploaded Songs", systemImage: "cloud", action: openUploads)
            }
        }
    }

    private func openUploads() {
        AppRouter.shared.open(.autoPlaylist(.uploaded))
    }
}
