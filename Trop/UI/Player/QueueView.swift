//
//  QueueView.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

import SwiftUI

struct QueueView: View {
    private let np = NowPlaying.shared

    @Binding var showQueue: Bool
    @Binding var isShuffleOn: Bool
    @Binding var isRepeatOn: Bool
    /// The last try to extend the radio added nothing.
    @State private var extendFailed = false
    /// Up Next lists the whole queue, not just what's after the song.
    @State private var wholeQueue = false

    var body: some View {
        queueContent
            .simultaneousGesture(backSwipeGesture)
    }

    private var backSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 16)
            .onEnded { value in
                let isHorizontal = abs(value.translation.width) > abs(value.translation.height)
                guard value.startLocation.x <= 28,
                      isHorizontal,
                      value.translation.width > 80 else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    showQueue = false
                }
            }
    }

    // MARK: - Queue Content

    private var queueContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Up Next")
                    .font(.title2.bold())
                Spacer()
                if np.queueIndex > 0 {
                    // The songs already played are in the queue too.
                    wholeQueueButton
                }
                Button { showQueue = false } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(IconPressStyle(disc: .white, motion: .deflate))
                .accessibilityLabel("Close queue")
            }
            .foregroundStyle(.white)
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.top, 8)
            playbackPillsRow

            ScrollViewReader { proxy in
                List {
                    if np.queueSongs.isEmpty {
                        emptyQueueRow
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    } else {
                        let first = firstRow
                        if first >= np.queueSongs.count {
                            nothingNextRow
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                        ForEach(Array(Array(queueRows.enumerated()).dropFirst(first)), id: \.element.id) { index, row in
                            queueRow(song: row.song, index: index)
                        }
                        // Offsets count from the first row shown.
                        .onMove { source, destination in
                            np.moveQueueSongs(from: IndexSet(source.map { $0 + first }), to: destination + first)
                        }
                        extendRadioRow
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.colorScheme, .dark)
                .scrollIndicators(.hidden)
                .layoutPriority(1)
                .onAppear {
                    if np.queueSongs.indices.contains(np.queueIndex) {
                        proxy.scrollTo(np.queueSongs[np.queueIndex].videoId, anchor: .center)
                    }
                }
                .onChange(of: wholeQueue) { _, isWhole in
                    // The whole queue opens on the playing song, a few rows down.
                    let rows = queueRows
                    let above = isWhole ? max(np.queueIndex - 2, 0) : firstRow
                    if rows.indices.contains(above) {
                        proxy.scrollTo(rows[above].id, anchor: .top)
                    }
                }
            }
        }
    }

    /// The queue with a unique id per row: the video id, plus a counter for
    /// repeats, since the same song can be queued more than once.
    private var queueRows: [(id: String, song: SongItem)] {
        var seen: [String: Int] = [:]
        return np.queueSongs.map { song in
            let count = seen[song.videoId, default: 0]
            seen[song.videoId] = count + 1
            return (count == 0 ? song.videoId : "\(song.videoId)#\(count)", song)
        }
    }

    /// The queue's first song Up Next shows.
    private var firstRow: Int {
        wholeQueue ? 0 : min(np.queueIndex + 1, np.queueSongs.count)
    }

    // MARK: - Queue Sub-Views

    private var wholeQueueButton: some View {
        Button { wholeQueue.toggle() } label: {
            Text(wholeQueue ? "Show next" : "Show all")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(.white.opacity(0.07)))
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ZoomPressStyle())
        .sensoryFeedback(.selection, trigger: wholeQueue)
    }

    private var nothingNextRow: some View {
        Text("Nothing after this song.")
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.4))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }

    private var playbackPillsRow: some View {
        HStack(spacing: 8) {
            pillButton(isOn: $isShuffleOn, icon: "shuffle") {
                if isShuffleOn {
                    np.shuffleQueue()
                } else {
                    np.disableShuffle()
                }
            }
            pillButton(isOn: $isRepeatOn, icon: "repeat")
            QueueDownloadButton(songs: np.queueSongs)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    /// The end of the list: adds more songs like the ones in the queue.
    private var extendRadioRow: some View {
        VStack(spacing: 8) {
            Button {
                Task { extendFailed = await !np.extendQueue() }
            } label: {
                HStack(spacing: 8) {
                    if np.isExtendingQueue {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    Text("Extend Radio")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(Capsule().fill(.white.opacity(0.07)))
                .contentShape(Capsule())
            }
            .buttonStyle(ZoomPressStyle())
            .disabled(np.isExtendingQueue)
            if extendFailed {
                Text("No more songs found. Check your connection and try again.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .onChange(of: np.queueSongs.count) { extendFailed = false }
    }

    private func pillButton(isOn: Binding<Bool>, icon: String, action: (() -> Void)? = nil) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            action?()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .glyphMotion(icon == "shuffle" ? .crossSwap : .repeatTurn, trigger: isOn.wrappedValue)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    Capsule()
                        .fill(isOn.wrappedValue ? .white.opacity(0.15) : .white.opacity(0.07))
                )
        }
        .buttonStyle(ZoomPressStyle())
        .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
        .accessibilityLabel(icon == "shuffle" ? "Shuffle" : "Repeat")
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
    }

    private var emptyQueueRow: some View {
        HStack {
            Spacer()
            Text("Queue is empty")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.4))
            Spacer()
        }
        .padding(.vertical, 24)
    }

    // MARK: - Actions

    private func queueRow(song: SongItem, index: Int) -> some View {
        let isCurrent = index == np.queueIndex

        return Button {
            playSong(at: index)
        } label: {
            QueueSongRow(
                song: song,
                isCurrent: isCurrent,
                isPlayed: index < np.queueIndex
            )
            .background(QueueDragPreviewFix())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        // Always a real view, clear when not current: an empty background
        // lets the list fall back to its own cell background, which stays
        // dark on a row after it is dragged.
        .listRowBackground(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(isCurrent ? 0.08 : 0))
                .padding(.horizontal, 12)
        )
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                withAnimation(.spring(response: 0.3)) {
                    removeSong(at: index)
                }
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    private func playSong(at index: Int) {
        guard np.queueSongs.indices.contains(index), np.queueSongs[index].isPlayable,
              SwitchFade.shared.pick(np.queueSongs[index].videoId) else { return }
        np.lastManualSkipTime = Date()
        np.moveQueueIndex(to: index)
        np.playCurrentSong(logContext: "resolveAndPlay", manageResolvingFlag: false)
    }

    private func removeSong(at index: Int) {
        guard np.queueSongs.indices.contains(index) else { return }
        let wasCurrent = index == np.queueIndex
        let removedVideoId = np.queueSongs[index].videoId
        np.removeQueueSong(at: index)
        if wasCurrent {
            if np.queueSongs.isEmpty {
                np.queueIndex = 0
                np.isPlaying = false
                np.persistQueueState()
                Task { @MainActor in PlayerController.shared.setPaused(true) }
                return
            }
            let nextIndex = min(index, np.queueSongs.count - 1)
            np.queueIndex = nextIndex
            np.playCurrentSong(logContext: "removeSong", manageResolvingFlag: false, skipsOnFailure: true)
        } else {
            np.repairQueueIndex()
        }
        np.persistQueueState()
        if !wasCurrent && removedVideoId == np.videoId {
            np.repairQueueIndex()
        }
    }
}

// MARK: - Download All

/// Downloads every song of the queue; shows how many are left, then a checkmark.
private struct QueueDownloadButton: View {
    let songs: [SongItem]
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        let missing = songs.filter { $0.isAvailable && !LocalSong.isLocal($0.videoId) && !downloads.downloadedIds.contains($0.videoId) }
        let running = missing.filter { downloads.state(for: $0.videoId).isDownloading }.count
        Button {
            downloads.download(songs: missing)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: missing.isEmpty ? "checkmark" : "arrow.down.to.line")
                if running > 0 { Text("\(running)").monospacedDigit() }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Capsule().fill(.white.opacity(running > 0 ? 0.15 : 0.07)))
        }
        .buttonStyle(ZoomPressStyle())
        .disabled(missing.count == running)
        .accessibilityLabel("Download all songs")
        .accessibilityValue(missing.isEmpty ? "Downloaded" : "\(missing.count) left")
    }
}

// MARK: - Queue Song Row

struct QueueSongRow: View {
    let song: SongItem
    var isCurrent = false
    var isPlayed = false

    var body: some View {
        HStack(spacing: 12) {
            AsyncImageView(url: song.thumbnailUrl, videoId: song.videoId)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .opacity(isPlayed ? 0.5 : 1)
                .greyedOut(!isCurrent && !song.isPlayable)

            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(
                    text: song.title,
                    font: .body.weight(isCurrent ? .semibold : .medium),
                    frameHeight: 24,
                    textColor: titleColor
                )

                let artistStr = song.artists.map(\.name).joined(separator: ", ")
                if !artistStr.isEmpty {
                    Text(artistStr)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(isPlayed ? 0.35 : 0.6))
                        .lineLimit(1)
                }
            }
            .greyedOut(!isCurrent && !song.isPlayable)

            Spacer()

            DownloadedBadge(videoId: song.videoId)

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.leading, 4)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.25), value: isCurrent)
    }

    private var titleColor: Color {
        isPlayed && !isCurrent ? Color.white.opacity(0.45) : .white
    }
}
