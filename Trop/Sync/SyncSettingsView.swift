//
//  SyncSettingsView.swift
//  Trop
//

import SwiftUI

/// Settings › the account page › Settings Sync: shows and saves the code, makes one, or takes one from another Woof app.
struct SyncSettingsView: View {
    @State private var entry = ""
    @State private var work: Work?
    @State private var isSaving = false
    @State private var isCopied = false
    @State private var confirmsChange = false
    @State private var confirmsNew = false
    @State private var asksForCode = false
    @FocusState private var isEntering: Bool
    @State private var makeError: String?
    @State private var entryError: String?
    private let account = SyncAccount.shared
    private let sync = SettingsSync.shared

    private enum Work {
        case making, checking
    }

    var body: some View {
        List {
            codeSection
            if account.code != nil { statusSection }
            entrySection
        }
        .navigationTitle("Settings Sync")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerTracksScroll()
        .saveCodeSheet(isPresented: $isSaving, code: account.code) {}
        .newCodeAlert(isPresented: $asksForCode, onUse: { isEntering = true }, onMake: makeCode)
        .alert("Replace your lost code?", isPresented: $confirmsNew) {
            Button("Cancel", role: .cancel) {}
            Button("Make a New Code", action: makeCode)
        } message: {
            Text("Woof Music won’t keep the old one. If another Woof app has a newer code, use that one instead.")
        }
        .alert("Replace your sync code?", isPresented: $confirmsChange) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Code", role: .destructive, action: useEntry)
        } message: {
            Text("Save your current code first. Woof Music won’t keep it, and nobody can get it back for you. "
                + "This iPhone then takes the other code’s settings.")
        }
    }

    private var codeSection: some View {
        Section {
            if let code = account.code {
                Text(code)
                    .font(.title3.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .accessibilityLabel(SyncCode.spoken(code))
                Button("Save Code", systemImage: "square.and.arrow.up") { isSaving = true }
                Button(isCopied ? "Copied" : "Copy Code", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = code
                    isCopied = true
                }
                if account.isLost { workingButton("Make a New Code", .making) { confirmsNew = true } }
            } else {
                workingButton("Make a Code", .making) { asksForCode = true }
            }
            if let makeError { errorRow(makeError) }
        } header: {
            Text("Your Sync Code")
        } footer: {
            Text(account.isLost
                ? "Woof Cloud doesn’t know this code any more. Your settings are still on this iPhone. "
                    + "Make a new code to sync them again, then enter that code on your other devices."
                : "One code works in every Woof app. Anyone who has this code can open your synced data, "
                    + "and if you lose it, nobody can get it back for you. "
                    + "Woof Cloud deletes a code that no Woof app has used for 6 months.")
        }
    }

    private var statusSection: some View {
        Section {
            LabeledContent("Settings") {
                switch sync.state {
                case .syncing: ProgressView()
                case .failed: Text("Not Synced")
                case .idle:
                    if let date = sync.lastSync {
                        Text("Synced \(date.formatted(date: .abbreviated, time: .shortened))")
                    } else {
                        Text("Not Synced Yet")
                    }
                }
            }
            Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") { sync.start(.asked) }
                .disabled(sync.state == .syncing)
            if case .failed(let message) = sync.state { errorRow(message) }
        } header: {
            Text("What Syncs")
        } footer: {
            Text("Your settings sync with Woof Music on your iPhone and computer. They’re encrypted before they leave this iPhone. "
                + "Sign-ins, history, downloads, the equalizer, Incognito, Listen Together and the app icon don’t sync.")
        }
    }

    private var entrySection: some View {
        Section {
            TextField("XXXX-XXXX-XXXX-XXXX", text: $entry)
                .font(.body.monospaced())
                .syncCodeKeyboard()
                .focused($isEntering)
                .onSubmit(checkEntry)
                .accessibilityLabel("Sync code")
            workingButton("Use This Code", .checking, action: checkEntry)
                .disabled(entry.isEmpty)
            if let entryError { errorRow(entryError) }
        } header: {
            Text(account.code == nil ? "Already Have a Code?" : "Use Another Code")
        } footer: {
            Text("If another Woof app has a different code, use one of them in both. In WoofPlay, it’s in Settings › Sync. "
                + "This iPhone takes the settings already synced with the code you enter.")
        }
    }

    private func workingButton(_ title: String, _ kind: Work, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                if work == kind { ProgressView() }
            }
        }
        .disabled(work != nil)
    }

    private func errorRow(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func makeCode() {
        run(.making) {
            try await account.makeCode()
            isCopied = false
        } failed: {
            makeError = $0
        }
    }

    private func checkEntry() {
        guard !entry.isEmpty, work == nil else { return }
        if SyncCode.normalized(entry) == nil {
            entryError = SyncError.badCode.localizedDescription
        } else if account.code == nil {
            useEntry()
        } else {
            confirmsChange = true
        }
    }

    private func useEntry() {
        run(.checking) {
            try await account.use(entry)
            entry = ""
            isCopied = false
        } failed: {
            entryError = $0
        }
    }

    private func run(
        _ kind: Work, _ request: @escaping @MainActor () async throws -> Void, failed: @escaping @MainActor (String) -> Void
    ) {
        guard work == nil else { return }
        work = kind
        makeError = nil
        entryError = nil
        Task { @MainActor in
            do {
                try await request()
            } catch {
                failed(error.localizedDescription)
                UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
            }
            work = nil
        }
    }
}

extension View {
    /// The keyboard for typing a sync code.
    func syncCodeKeyboard() -> some View {
        keyboardType(.asciiCapable)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .submitLabel(.continue)
    }

    /// Asks before making a code. Each new code is a separate account, so two apps with their own codes don't sync together.
    func newCodeAlert(isPresented: Binding<Bool>, onUse: @escaping () -> Void, onMake: @escaping () -> Void) -> some View {
        alert("Does another Woof app have a code?", isPresented: isPresented) {
            Button("Use That Code", action: onUse)
                .keyboardShortcut(.defaultAction)
            Button("Make a New Code", action: onMake)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("One code works in every Woof app. In WoofPlay, it’s in Settings › Sync. A new code would be separate from that one.")
        }
    }

    /// The share sheet for a sync code. `onSave` runs only if the code was really saved or sent somewhere.
    func saveCodeSheet(isPresented: Binding<Bool>, code: String?, onSave: @escaping () -> Void) -> some View {
        sheet(isPresented: isPresented) {
            if let code {
                SaveCodeSheet(code: code) { didSave in
                    isPresented.wrappedValue = false
                    if didSave { onSave() }
                }
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
            }
        }
    }
}

/// A `ShareLink` can't say whether the person saved anything or closed the sheet.
private struct SaveCodeSheet: UIViewControllerRepresentable {
    let code: String
    let onFinish: (Bool) -> Void

    private static let file = URL.temporaryDirectory.appending(path: "Woof Sync Code.txt")

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let text = "Woof sync code: \(code)\n\nKeep it private. Anyone who has it can open your synced data.\n"
        // A file, so the sheet also offers Save to Files. It's deleted when the sheet closes.
        var item: Any = text
        if (try? Data(text.utf8).write(to: Self.file, options: [.atomic, .completeFileProtection])) != nil { item = Self.file }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, isDone, _, _ in onFinish(isDone) }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}

    static func dismantleUIViewController(_ sheet: UIActivityViewController, coordinator: ()) {
        try? FileManager.default.removeItem(at: file)
    }
}
