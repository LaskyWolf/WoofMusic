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
    private let plays = PlaySync.shared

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
                + "This iPhone then takes the other code’s settings, and its plays join this iPhone’s.")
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
                ? "Woof Cloud doesn’t know this code any more. Your settings and plays are still on this iPhone. "
                    + "Make a new code to sync them again, then enter that code on your other devices."
                : "One code works in every Woof app. Anyone who has this code can open your synced data, "
                    + "and if you lose it, nobody can get it back for you. "
                    + "Woof Cloud deletes a code that no Woof app has used for 6 months.")
        }
    }

    private var statusSection: some View {
        Section {
            LabeledContent("Settings") {
                if sync.state == .syncing { ProgressView() } else { Text(sync.summary) }
            }
            LabeledContent("Plays") {
                if plays.state == .syncing {
                    ProgressView()
                } else {
                    Text(AccountState.shared.isLoggedIn ? plays.state.summary(lastSync: plays.lastSync) : "Sign In to Sync")
                }
            }
            Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                sync.start(.asked)
                plays.start(isAsked: true)
            }
            .disabled(sync.state == .syncing || plays.state == .syncing)
            if case .failed(let message) = sync.state { errorRow(message) }
            if case .failed(let message) = plays.state, plays.state != sync.state { errorRow(message) }
        } header: {
            Text("What Syncs")
        } footer: {
            Text("Your settings, except Appearance, and each account’s plays sync with Woof Music on your other devices. "
                + "Plays fill History, Recap and the badges. Devices shows what plays on your other devices, "
                + "and your last queue can go on there. "
                + "It’s all encrypted before it leaves this iPhone. "
                + "Sign-ins, search history, downloads, the equalizer, Incognito and Listen Together don’t sync.")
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
                + "This iPhone takes the settings already synced with the code you enter, and adds its plays.")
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

extension SettingsSync {
    var summary: String { state.summary(lastSync: lastSync) }
}

extension SettingsSync.State {
    func summary(lastSync: Date?) -> String {
        switch self {
        case .syncing: "Syncing…"
        case .failed: "Not Synced"
        case .idle: lastSync.map { "Synced \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not Synced Yet"
        }
    }
}

/// The account page's way to Settings Sync: a list row that shows the code, in the gold of the pup's name tag.
struct SyncCodeCard: View {
    private let account = SyncAccount.shared
    private let sync = SettingsSync.shared

    private var status: (text: String, isProblem: Bool) {
        Self.status(hasCode: account.code != nil, isLost: account.isLost, state: sync.state, summary: sync.summary)
    }

    static func status(
        hasCode: Bool, isLost: Bool, state: SettingsSync.State, summary: String
    ) -> (text: String, isProblem: Bool) {
        if !hasCode { return ("Make a code, or use the one from another Woof app.", false) }
        if isLost { return ("This code no longer works. Tap to replace it.", true) }
        if case .failed = state { return (summary, true) }
        return (summary, false)
    }

    var body: some View {
        NavigationLink {
            SyncSettingsView()
        } label: {
            VStack(alignment: .leading, spacing: DesignTokens.cardInnerSpacing) {
                HStack(spacing: 8) {
                    Image(systemName: "icloud")
                        .accessibilityHidden(true)
                    Text("Settings Sync")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                codeText
                    .font(.bricolage(34, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if status.isProblem {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .accessibilityHidden(true)
                    }
                    Text(status.text)
                }
                .font(.subheadline)
            }
            .foregroundStyle(PupShape.nose)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        // The list's own arrow is too faint on gold, so the card has one.
        .navigationLinkIndicatorVisibility(.hidden)
        .listRowBackground(PupShape.gold)
    }

    @ViewBuilder
    private var codeText: some View {
        if let code = account.code {
            Text(verbatim: SyncCode.onTwoLines(code))
                .accessibilityLabel(SyncCode.spoken(code))
        } else {
            Text("No code yet")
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
