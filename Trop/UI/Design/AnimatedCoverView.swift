//
//  AnimatedCoverView.swift
//  Trop
//

import AVFoundation
import Combine
import SwiftUI

/// Goes over a still cover and fades in the official animated one, when there is one.
struct AnimatedCoverView: View {
    let query: AnimatedCoverQuery?
    let shape: AnimatedCoverShape
    /// Off while something covers it.
    var isActive = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var video: URL?
    @State private var isOnScreen = true
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var isAllowed: Bool { SettingsStore.shared.animatedCovers && !reduceMotion && !isLowPower }

    private struct Request: Equatable {
        let query: AnimatedCoverQuery?
        let isAllowed: Bool
        /// Tries again when the phone joins Wi-Fi.
        let network: Int
    }

    var body: some View {
        ZStack {
            if let video, isAllowed {
                LoopingVideo(url: video, isPlaying: isActive && isOnScreen && scenePhase == .active)
                    .id(video)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onScrollVisibilityChange(threshold: 0.05) { isOnScreen = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: Request(query: query, isAllowed: isAllowed, network: Connectivity.shared.changes)) {
            guard isAllowed, let query else {
                video = nil
                return
            }
            let files = await AnimatedCovers.shared.files(for: query, shape)
            guard !Task.isCancelled else { return }
            video = files?.video
        }
    }
}

private struct LoopingVideo: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool

    func makeUIView(context: Context) -> LoopingVideoView { LoopingVideoView(url: url) }

    func updateUIView(_ view: LoopingVideoView, context: Context) {
        if isPlaying { view.player.play() } else { view.player.pause() }
    }

    static func dismantleUIView(_ view: LoopingVideoView, coordinator: ()) {
        view.looper?.disableLooping()
        view.player.removeAllItems()
    }
}

private final class LoopingVideoView: UIView {
    let player = AVQueuePlayer()
    private(set) var looper: AVPlayerLooper?
    private var readiness: NSKeyValueObservation?

    override static var layerClass: AnyClass { AVPlayerLayer.self }

    init(url: URL) {
        super.init(frame: .zero)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        alpha = 0
        guard let layer = layer as? AVPlayerLayer else { return }
        layer.videoGravity = .resizeAspectFill
        layer.player = player
        // The still cover shows until the first frame is there.
        readiness = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { UIView.animate(withDuration: 0.4) { self?.alpha = 1 } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
