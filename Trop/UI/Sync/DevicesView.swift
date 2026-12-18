//
//  DevicesView.swift
//  Trop
//

import SwiftUI

private extension Device {
    var symbol: String { kind == "computer" ? "laptopcomputer" : "iphone" }
}

// MARK: - Sheet

/// This iPhone and the other devices, with what each one plays. Choosing one moves the music there.
struct DevicesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsSync = false
    /// Settings Sync opens in this sheet, and scrolling it must not change the mini player.
    @State private var scrollState = MiniPlayerScrollState()
    private let devices = Devices.shared
    private let account = SyncAccount.shared
    private let np = NowPlaying.shared

    var body: some View {
        NavigationStack {
            Group {
                if account.code == nil || account.isLost {
                    noCode
                } else {
                    list
                }
            }
            .navigationTitle("Devices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showsSync) { SyncSettingsView() }
        }
        .environment(scrollState)
        .appSheetChrome()
    }

    private var noCode: some View {
        ContentUnavailableView {
            Label(account.code == nil ? "No Sync Code" : "Your Code No Longer Works", systemImage: "macbook.and.iphone")
        } description: {
            Text("With the same sync code, your devices show what each other plays, and can move the music between them.")
        } actions: {
            Button("Open Settings Sync") { showsSync = true }
                .buttonStyle(.bordered)
        }
    }

    private var list: some View {
        List {
            Section {
                thisDevice
                if devices.isConnected {
                    ForEach(devices.others) { row(for: $0) }
                } else {
                    HStack(spacing: DesignTokens.rowSpacing) {
                        ProgressView()
                        Text("Connecting to your other devices…")
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text(footer)
            }
            if let offer = devices.offer { saved(offer) }
        }
        .animation(.default, value: devices.others.map(\.id))
        .animation(.default, value: devices.isConnected)
        .animation(.default, value: devices.offer?.at)
    }

    /// The last music of a device that isn't connected, which can go on here.
    private func saved(_ offer: SavedSession) -> some View {
        Section {
            DeviceRow(
                name: offer.device.name,
                symbol: offer.device.symbol,
                song: offer.queue.song?.title,
                isPlaying: false,
                isActive: false,
                isMoving: false,
                action: devices.isMoving ? nil : { devices.playOffer() },
                isSaved: true
            )
            .swipeActions {
                Button("Hide") { devices.hideOffer() }
            }
        } footer: {
            Text("Not connected now. Choose it to go on with its music here.")
        }
    }

    private var footer: String {
        if !devices.isConnected { return "If this takes long, check your internet connection. Woof Music keeps trying." }
        if devices.others.isEmpty { return "Open Woof Music on another device with the same sync code to see it here." }
        return "Choose a device to move the music there."
    }

    /// The other device that has the music. Nil while this iPhone plays.
    private var active: RemoteDevice? { np.isPlaying ? nil : devices.inBar }

    private var thisDevice: some View {
        let source = devices.isMoving ? nil : active?.id
        return DeviceRow(
            name: "This iPhone",
            symbol: "iphone",
            song: np.videoId == nil ? nil : np.title,
            isPlaying: np.isPlaying,
            isActive: np.isPlaying,
            isMoving: devices.isMovingHere,
            action: source == nil ? nil : {
                if let source { devices.playHere(from: source) }
            }
        )
    }

    private func row(for device: RemoteDevice) -> some View {
        let isActive = device.id == active?.id
        let canMove = np.videoId != nil && !isActive && !devices.isMoving
        return DeviceRow(
            name: device.device.name,
            symbol: device.device.symbol,
            song: device.song?.title,
            isPlaying: device.isPlaying,
            isActive: isActive,
            isMoving: devices.isSending(to: device.id),
            action: canMove ? { devices.play(on: device.id) } : nil
        )
    }
}

private struct DeviceRow: View {
    let name: String
    let symbol: String
    let song: String?
    let isPlaying: Bool
    let isActive: Bool
    let isMoving: Bool
    /// Moves the music to this device. Nil when there's nothing to move there.
    let action: (() -> Void)?
    /// The saved session of a device that isn't connected: choosing it plays it here.
    var isSaved = false

    private var status: String {
        if isMoving { return "Moving the music here…" }
        guard let song else { return "Nothing playing" }
        if isSaved { return "Last played: \(song)" }
        return isPlaying ? song : "Paused: \(song)"
    }

    var body: some View {
        if let action {
            Button {
                Haptics.selection()
                action()
            } label: {
                label
            }
            .accessibilityHint(isSaved ? "Plays it on this iPhone" : "Moves the music to this device")
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: DesignTokens.rowSpacing) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary))
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .foregroundStyle(Color.primary)
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isMoving {
                ProgressView()
            } else if isActive {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
