//
//  MusicVideoView.swift
//  Trop
//

import AVFoundation
import SwiftUI

/// Covers the song's cover with its music video, once it's ready.
struct MusicVideoView: View {
    let videoId: String
    /// Fills its frame and crops the rest. Otherwise the whole picture shows.
    let fillsFrame: Bool
    /// Off while something covers the video, or the app is in the background.
    let isActive: Bool

    private let np = NowPlaying.shared
    @State private var picture: MusicVideoPicture?
    @State private var isUnavailable = false

    private static let followInterval = Duration.milliseconds(500)

    /// The song's sound is what is playing now.
    private var isInPlayer: Bool { np.videoId == videoId && !np.isLoadingTrack }

    var body: some View {
        ZStack {
            if let picture {
                VideoLayer(player: picture.player, fillsFrame: fillsFrame)
                    .opacity(picture.isReady ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: picture.isReady)
            }
        }
        // In the middle of a picture that fills its frame: the Immersive one fades out at the bottom.
        .overlay(alignment: fillsFrame ? .center : .bottom) { failureLabel }
        .allowsHitTesting(false)
        .task(id: videoId) {
            isUnavailable = false
            let loaded = await MusicVideoPicture.load(videoId, isCropped: fillsFrame)
            guard !Task.isCancelled else { return }
            picture = loaded
            isUnavailable = loaded == nil
        }
        // Starts again whenever one of these changes, so the picture pauses and plays with the sound.
        .task(id: [isActive, np.isPlaying, isInPlayer, picture != nil]) { await followSound() }
        .onDisappear {
            picture?.player.replaceCurrentItem(with: nil)
            picture = nil
        }
    }

    @ViewBuilder private var failureLabel: some View {
        if isUnavailable || picture?.hasFailed == true {
            Text("The video couldn't load")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.7), in: .capsule)
                .padding(.bottom, 12)
        }
    }

    private func followSound() async {
        while !Task.isCancelled {
            if isInPlayer {
                picture?.follow(playbackClock(), isPlaying: isActive && np.isPlaying)
            } else {
                picture?.player.pause()
            }
            // The app can't keep working on it in the background.
            if !isActive { return }
            try? await Task.sleep(for: Self.followInterval)
        }
    }
}

private struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer
    let fillsFrame: Bool

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        update(view)
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) { update(view) }

    private func update(_ view: LayerView) {
        guard let layer = view.layer as? AVPlayerLayer else { return }
        layer.videoGravity = fillsFrame ? .resizeAspectFill : .resizeAspect
        if layer.player !== player { layer.player = player }
    }
}
