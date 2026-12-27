//
//  AddSongFilesButton.swift
//  Trop
//
//  The Add Files button and iOS's file picker behind it.
//

import AVFoundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ffmpegkit

struct AddSongFilesButton: View {
    var body: some View {
        Button("Add Files…", systemImage: "folder.badge.plus") {
            SongFilePicker.shared.show(types: SongFiles.types) { SongFiles.shared.add($0) }
        }
    }
}

/// iOS's file picker. It hands over copies, and downloads iCloud files first.
@MainActor
final class SongFilePicker: NSObject, UIDocumentPickerDelegate {
    static let shared = SongFilePicker()

    private static let retryDelay = Duration.milliseconds(100)
    private static let maxRetries = 10
    private var onPick: (([URL]) -> Void)?

    func show(types: [UTType], onPick: @escaping ([URL]) -> Void) {
        self.onPick = onPick
        Task {
            var retries = 0
            // A menu that's still closing blocks the picker.
            while topViewController()?.presentedViewController != nil, retries < Self.maxRetries {
                try? await Task.sleep(for: Self.retryDelay)
                retries += 1
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.allowsMultipleSelection = true
            picker.delegate = self
            topViewController()?.present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        onPick?(urls)
        onPick = nil
    }
}
