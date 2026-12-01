//
//  DevicesView.swift
//  Trop
//

import Combine
import SwiftUI

extension View {
    /// What another device plays, or last played, above the mini player.
    func deviceBar() -> some View { modifier(DeviceBarInset()) }
}

private extension Device {
    var symbol: String { kind == "computer" ? "laptopcomputer" : "iphone" }
}

// MARK: - Bar

private struct DeviceBarInset: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTyping = false
    @State private var showsDevices = false
    private let devices = Devices.shared

    func body(content: Content) -> some View {
        // While typing it would sit on the keyboard.
        let remote = isTyping ? nil : devices.inBar
        let offer = isTyping || remote != nil ? nil : devices.offer
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let remote {
                    DeviceBar(device: remote.device, song: remote.song, remote: remote) { showsDevices = true }
                        .transition(barTransition)
                } else if let offer {
                    DeviceBar(device: offer.device, song: offer.queue.song, remote: nil) { showsDevices = true }
                        .transition(barTransition)
                }
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: remote?.id)
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.25), value: offer?.at)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isTyping = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isTyping = false
            }
            .sheet(isPresented: $showsDevices) { DevicesView() }
    }

    private var barTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}

private struct DeviceBar: View {
    let device: Device
    let song: DeviceSong?
    /// Nil for the saved session: its device isn't connected, so nothing can control it.
    let remote: RemoteDevice?
    let onOpen: () -> Void
    private let devices = Devices.shared

    private static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    /// Enough for most titles. With less room the buttons get their own row.
    private static let songWidth: CGFloat = 180

    private var status: String {
        guard let remote else { return "Last played on \(device.name)" }
        return remote.isPlaying ? "Playing on \(device.name)" : "Paused on \(device.name)"
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                songPart.frame(minWidth: Self.songWidth, idealWidth: Self.songWidth, maxWidth: .infinity)
                buttons(areSpread: false)
            }
            VStack(spacing: 0) {
                songPart
                buttons(areSpread: true)
            }
        }
        // The buttons stop fitting in one row past this size.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            if let remote { DeviceProgressLine(device: remote) }
        }
        .clipShape(Self.shape)
        .glassEffect(.regular, in: Self.shape)
        .padding(.horizontal, DesignTokens.screenHPadding)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(status)
    }

    @ViewBuilder
    private var songPart: some View {
        if remote == nil {
            songLabel
                .accessibilityElement()
                .accessibilityLabel(spokenSong)
        } else {
            Button(action: onOpen) { songLabel }
                .buttonStyle(.plain)
                .accessibilityLabel(spokenSong)
                .accessibilityHint("Opens Devices")
        }
    }

    private var songLabel: some View {
        HStack(spacing: 8) {
            AsyncImageView(url: song?.thumbnail, videoId: song?.id)
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(song?.title ?? "")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.primary)
                HStack(spacing: 4) {
                    Image(systemName: device.symbol)
                    Text(status)
                }
                .font(.caption)
                .foregroundStyle(Color.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var spokenSong: String {
        let artists = artistDisplayString(from: song?.artists ?? [])
        return [song?.title ?? "", artists, status].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func buttons(areSpread: Bool) -> some View {
        HStack(spacing: 8) {
            if let remote { controls(of: remote) }
            if areSpread { Spacer(minLength: 0) }
            playHere
            if remote == nil {
                control("xmark", label: "Close") { devices.hideOffer() }
            }
        }
    }

    private func controls(of remote: RemoteDevice) -> some View {
        HStack(spacing: 0) {
            control("backward.fill", label: "Previous song") { devices.command(.previous, on: remote.id) }
            control(remote.isPlaying ? "pause.fill" : "play.fill", label: remote.isPlaying ? "Pause" : "Play") {
                devices.command(remote.isPlaying ? .pause : .play, on: remote.id)
            }
            control("forward.fill", label: "Next song") { devices.command(.next, on: remote.id) }
        }
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.impact()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(IconPressStyle())
        .accessibilityLabel(label)
    }

    private var playHere: some View {
        Button {
            Haptics.impact()
            if let remote {
                devices.playHere(from: remote.id)
            } else {
                devices.playOffer()
            }
        } label: {
            Text(devices.isMoving ? "Moving…" : "Play Here")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(.tint)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.08), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ZoomPressStyle())
        .disabled(devices.isMoving)
    }
}

/// Moves on by itself between two messages.
private struct DeviceProgressLine: View {
    let device: RemoteDevice

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !device.isPlaying)) { _ in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.tint)
                    .frame(width: geometry.size.width * CGFloat(device.progress(at: .now)), height: 2)
            }
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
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
        }
        .animation(.default, value: devices.others.map(\.id))
        .animation(.default, value: devices.isConnected)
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

    private var status: String {
        if isMoving { return "Moving the music here…" }
        guard let song else { return "Nothing playing" }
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
            .accessibilityHint("Moves the music to this device")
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
