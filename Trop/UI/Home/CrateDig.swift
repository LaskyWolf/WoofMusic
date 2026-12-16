//
//  CrateDig.swift
//  Trop
//

import SwiftUI

/// A record in the crate.
struct CrateRecord: Identifiable, Sendable {
    enum Cover: Sendable {
        case photo(UIImage)
        case drawn(StickerArt)
    }

    let id: String
    /// What VoiceOver says for its cover.
    let name: String
    let cover: Cover
    /// Too plain for a clue.
    var isPlain = false
    fileprivate var sample: [UInt8] = []

    /// How much of a cover's side the clue shows, around its middle.
    static let cluePart = 0.4
    /// In pixels. Sharp enough for the clue.
    private static let photoSide = 600

    fileprivate init(_ name: String, _ parts: [StickerArt.Part]) {
        id = name
        self.name = name
        cover = .drawn(StickerArt(parts: parts))
    }

    /// A downloaded song with its saved cover. It reads the file, so it belongs off the main thread.
    init?(title: String, file: URL) {
        let size = CGSize(width: Self.photoSide, height: Self.photoSide)
        guard let image = UIImage(contentsOfFile: file.path)?.preparingThumbnail(of: size),
              let picture = image.cgImage else { return nil }
        let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let edge = (1 - Self.cluePart) / 2
        let middle = whole.insetBy(dx: whole.width * edge, dy: whole.height * edge)
        guard let sample = Self.sample(of: picture, in: whole),
              let clue = Self.sample(of: picture, in: middle) else { return nil }
        id = file.lastPathComponent
        name = title
        cover = .photo(image)
        isPlain = CoverSample.isPlain(clue)
        self.sample = sample
    }

    private static func sample(of picture: CGImage, in part: CGRect) -> [UInt8]? {
        guard let cropped = picture.cropping(to: part) else { return nil }
        let side = CoverSample.side
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? pixels : nil
    }
}

/// Crate Dig's state. It lives in Offline Home, so a round goes on when the iPhone turns.
@MainActor
@Observable
final class CrateDigGame {
    private(set) var records = CrateRecord.drawn
    /// Apart from `round`, which changes ten times a second.
    private(set) var isPlaying = false
    private(set) var round: CrateDigRound?
    /// The record in front. It's between two records while one flips.
    private(set) var position: Double = 0
    /// The record that's being pulled out.
    private(set) var pulled: Int?
    private(set) var mistakes = 0
    private(set) var isLoading = false
    private(set) var lastScore: Int?
    private(set) var isNewBest = false
    private(set) var best = UserDefaults.standard.integer(forKey: CrateDigGame.bestKey)

    private static let bestKey = "crateDig.best"
    /// The most covers it opens to find different ones.
    private static let maxOpened = 60
    /// How long a pulled record stays up.
    private static let pullTime = Duration.milliseconds(350)

    var front: Int { Int(position.rounded()) }
    var target: CrateRecord? { round.map { records[$0.target] } }

    func start(isTimed: Bool) async {
        guard !isPlaying, !isLoading else { return }
        isLoading = true
        let saved = await Self.savedRecords()
        let drawn = CrateRecord.drawn.shuffled().prefix(CrateDigRound.recordCount - saved.count)
        records = (saved + drawn).shuffled()
        isLoading = false
        position = 0
        pulled = nil
        round = CrateDigRound(plain: records.map(\.isPlain), isTimed: isTimed)
        isPlaying = true
    }

    /// Downloaded songs with covers that are all different.
    private static func savedRecords() async -> [CrateRecord] {
        let files = downloadedCovers()
        return await Task.detached(priority: .userInitiated) { Self.differentRecords(files) }.value
    }

    /// Up to `maxOpened` downloaded songs, in random order, with a saved cover file.
    private static func downloadedCovers() -> [(title: String, file: URL)] {
        var seen = Set<String>()
        var songs: [(title: String, file: URL)] = []
        for track in DownloadManager.shared.tracks.shuffled() where songs.count < maxOpened {
            guard let file = DownloadCovers.shared.fileURL(for: track.id) else { continue }
            // Songs from one album share its address, so only one of them is opened.
            if let url = track.thumbnailUrl, !url.isEmpty, !seen.insert(url).inserted { continue }
            songs.append((track.title, file))
        }
        return songs
    }

    /// The first records whose covers look different, up to a round's worth. Opening the
    /// files is slow, so this runs off the main actor.
    private nonisolated static func differentRecords(_ files: [(title: String, file: URL)]) -> [CrateRecord] {
        var picked: [CrateRecord] = []
        for song in files where picked.count < CrateDigRound.recordCount {
            guard let record = CrateRecord(title: song.title, file: song.file) else { continue }
            if !picked.contains(where: { CoverSample.isSame($0.sample, record.sample) }) { picked.append(record) }
        }
        return picked
    }

    func flip(to place: Double) {
        guard isPlaying else { return }
        let old = front
        position = min(max(place, 0), Double(records.count - 1))
        if front != old { Haptics.selection() }
    }

    /// Pulls out the record in front.
    func pull() {
        guard isPlaying, pulled == nil, var current = round else { return }
        let record = front
        let isRight = current.pull(record)
        round = current
        pulled = record
        if isRight {
            Haptics.success()
        } else {
            mistakes += 1
            Haptics.error()
        }
        if current.isOver {
            stop()
        } else {
            let clue = target.map { "Find \($0.name)" } ?? ""
            UIAccessibility.post(notification: .announcement, argument: isRight ? "Right. \(clue)" : "Not that one.")
        }
        Task {
            try? await Task.sleep(for: Self.pullTime)
            pulled = nil
        }
    }

    func spend(_ seconds: Double) {
        round?.spend(seconds)
        if round?.isOver == true { stop() }
    }

    func stop() {
        guard let ended = round else { return }
        lastScore = ended.found
        isNewBest = ended.isTimed && ended.found > best
        if isNewBest {
            best = ended.found
            UserDefaults.standard.set(best, forKey: Self.bestKey)
        }
        round = nil
        isPlaying = false
        position = position.rounded()
    }
}

/// Where everything goes, in the drawing's own points. The card scales it to fit.
private struct CrateScene {
    let size: CGSize
    /// Where the floor starts.
    let floor: CGFloat
    /// The neck of the pup, whose head is all that shows.
    let pup: CGPoint
    /// The middle of the speech bubble.
    let bubble: CGPoint
    /// Turns the bubble's tail from the left toward the pup, in degrees.
    let tailTurn: Double
    /// The middle of the top edge of the front record.
    let record: CGPoint

    static let portrait = CrateScene(
        size: CGSize(width: 370, height: 470), floor: 390, pup: CGPoint(x: 72, y: 136),
        bubble: CGPoint(x: 206, y: 104), tailTurn: 0, record: CGPoint(x: 185, y: 250)
    )
    static let landscape = CrateScene(
        size: CGSize(width: 490, height: 270), floor: 210, pup: CGPoint(x: 60, y: 190),
        bubble: CGPoint(x: 158, y: 80), tailTurn: -45, record: CGPoint(x: 350, y: 70)
    )

    static let recordSide: CGFloat = 176
    static let clueSide: CGFloat = 100
    /// From the top of the front record to the bottom of the crate.
    private static let crateHeight: CGFloat = 198

    static let wall = Color(hex: 0x3a2418)
    static let floorColor = Color(hex: 0x26170f)
    private static let wood = Color(hex: 0xb5622f)
    private static let darkWood = Color(hex: 0x8a4b2c)

    /// What you tap to pull out the front record.
    var frontArea: CGRect {
        CGRect(x: record.x - Self.recordSide / 2, y: record.y, width: Self.recordSide, height: Self.crateHeight)
    }

    /// The pup, the empty speech bubble and the back of the crate.
    func drawBack(in context: GraphicsContext) {
        var head = context
        head.translateBy(x: pup.x, y: pup.y)
        head.scaleBy(x: 2, y: 2)
        head.drawSticker(edge: PupBrush.pupEdge) { brush in
            brush.drawFrontCollar()
            brush.drawFrontFace()
        }

        var speech = context
        speech.translateBy(x: bubble.x, y: bubble.y)
        speech.fill(Path(ellipseIn: CGRect(x: -58, y: -58, width: 116, height: 116)), with: .color(.white))
        speech.rotate(by: .degrees(tailTurn))
        speech.fill(PupShape.path("M-56 4L-78 14L-54 22Z"), with: .color(.white))

        let board = CGRect(x: record.x - 119, y: record.y - 36, width: 238, height: 26)
        context.fill(Path(roundedRect: board, cornerRadius: 6), with: .color(Self.darkWood))
    }

    /// The front of the crate, which hides the bottom of the records.
    func drawFront(in context: GraphicsContext) {
        var crate = context
        crate.translateBy(x: record.x, y: record.y)
        crate.fill(PupShape.path("M-129 140L129 140L119 198L-119 198Z"), with: .color(Self.wood))
        crate.stroke(PupShape.path("M-125 158L125 158M-121 180L121 180"), with: .color(Self.darkWood), lineWidth: 5)
    }
}

private struct CrateCoverView: View {
    let cover: CrateRecord.Cover

    var body: some View {
        switch cover {
        case .photo(let image):
            Image(uiImage: image)
                .resizable()
        case .drawn(let art):
            Canvas { context, size in
                context.scaleBy(x: size.width / 100, y: size.height / 100)
                context.drawSticker(art)
            }
        }
    }
}

/// One record. Those behind the front one are smaller and higher, and one that's flipped folds down toward you.
private struct CrateRecordView: View, Animatable {
    let cover: CrateRecord.Cover
    /// How many records are in front of it. A flipped one is at -1.
    var depth: Double
    /// From 0 in the crate to 1 pulled out.
    var lift: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(depth, lift) }
        set {
            depth = newValue.first
            lift = newValue.second
        }
    }

    /// How many records show.
    private static let visible: Double = 5
    private static let edge: CGFloat = 3
    /// How much smaller, and how much higher, each record is than the one in front of it.
    private static let shrink = 0.06
    private static let rise: Double = 13
    private static let fallDistance: Double = 130
    private static let liftDistance: Double = 64

    private var fall: Double { min(max(-depth, 0), 1) }
    private var back: Double { max(depth, 0) }
    private var fade: Double {
        depth < 0 ? 1 - max(fall - 0.6, 0) / 0.4 : min(max(Self.visible - depth, 0), 1)
    }
    private var drop: Double {
        fall * Self.fallDistance - back * Self.rise - lift * (1 - fall) * Self.liftDistance
    }

    var body: some View {
        let scale = 1 - back * Self.shrink
        ZStack {
            if fade > 0 {
                CrateCoverView(cover: cover)
                    .frame(width: CrateScene.recordSide, height: CrateScene.recordSide)
                    .padding(Self.edge)
                    .background(.white, in: .rect(cornerRadius: 5))
            }
        }
        .frame(width: CrateScene.recordSide, height: CrateScene.recordSide)
        .scaleEffect(x: scale, y: scale * (1 - fall * 0.9), anchor: .top)
        .offset(y: drop)
        .opacity(fade)
    }
}

/// Crate Dig, the game on Home while offline. The pup shows the middle of a cover, and you look for its record.
/// It has no sound, so downloaded songs keep playing, and it never uses the internet.
struct CrateDigCard: View {
    let game: CrateDigGame

    @Environment(SettingsStore.self) private var settings
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// The record in front when the drag began.
    @State private var dragStart: Double?
    @GestureState private var isTouching = false

    private static let radius: CGFloat = 18
    private static let minHeight: CGFloat = 200
    /// How far a drag flips one record, and how far a tap can move.
    private static let flipDistance: Double = 55
    private static let tapDistance: CGFloat = 8
    private static let tick = Duration.milliseconds(100)

    private var isLandscape: Bool { verticalSizeClass == .compact }
    private var scene: CrateScene { isLandscape ? .landscape : .portrait }
    private var isCounting: Bool { game.isPlaying && scenePhase == .active }

    var body: some View {
        let tallest = scene.size.height
        field
            .overlay(alignment: .top) {
                if game.isPlaying { hud }
            }
            .overlay {
                if !game.isPlaying { menu.transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.25), value: game.isPlaying)
            .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
            // The wall and the floor are dark.
            .environment(\.colorScheme, .dark)
            // It all has to show, because the page can't scroll during a round.
            .containerRelativeFrame(.vertical) { height, _ in
                min(tallest, max(height - DesignTokens.sectionGap, Self.minHeight))
            }
            .padding(.horizontal, DesignTokens.screenHPadding)
            .padding(.top, 8)
            .padding(.bottom, DesignTokens.sectionGap)
            .task(id: isCounting) { await count() }
    }

    /// Stops when the card or the app is out of sight.
    private func count() async {
        guard isCounting else { return }
        var last = ContinuousClock.now
        while game.isPlaying {
            guard (try? await Task.sleep(for: Self.tick)) != nil else { return }
            let now = ContinuousClock.now
            let passed: Duration = now - last
            game.spend(passed / Duration.seconds(1))
            last = now
        }
    }

    // MARK: Field

    private var field: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / scene.size.width, proxy.size.height / scene.size.height)
            ZStack(alignment: .bottom) {
                CrateScene.wall
                CrateScene.floorColor
                    .frame(height: (scene.size.height - scene.floor) * scale)
                crate
                    .frame(width: scene.size.width, height: scene.size.height)
                    .scaleEffect(scale, anchor: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
    }

    private var crate: some View {
        let scene = scene
        return ZStack {
            Canvas { context, _ in scene.drawBack(in: context) }
            clue
            ForEach(game.records.indices.reversed(), id: \.self) { index in
                CrateRecordView(
                    cover: game.records[index].cover,
                    depth: Double(index) - game.position,
                    lift: game.pulled == index ? 1 : 0
                )
                .position(x: scene.record.x, y: scene.record.y + CrateScene.recordSide / 2)
            }
            Canvas { context, _ in scene.drawFront(in: context) }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: game.pulled)
        .contentShape(Rectangle())
        // Only during a round, so a swipe on the card still scrolls the page otherwise.
        .gesture(dig, including: game.isPlaying ? .all : .subviews)
        .onChange(of: isTouching) { _, isTouching in
            // A drag that iOS cancels never ends, so the record would stay half flipped.
            if !isTouching { settle(at: game.position) }
        }
        .accessibilityElement()
        .accessibilityLabel(game.target.map { "Find \($0.name)" } ?? "")
        .accessibilityValue("\(game.records[game.front].name), \(game.front + 1) of \(game.records.count)")
        .accessibilityHint("Double-tap to pull out this record.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: settle(at: Double(game.front + 1))
            case .decrement: settle(at: Double(game.front - 1))
            @unknown default: break
            }
        }
        .accessibilityAction { game.pull() }
        .accessibilityHidden(!game.isPlaying)
    }

    /// The middle of the cover, enlarged.
    @ViewBuilder
    private var clue: some View {
        if let target = game.target {
            let side = CrateScene.clueSide / CrateRecord.cluePart
            CrateCoverView(cover: target.cover)
                .frame(width: side, height: side)
                .frame(width: CrateScene.clueSide, height: CrateScene.clueSide)
                .clipShape(Circle())
                .glyphMotion(.pop, trigger: target.id)
                .position(scene.bubble)
        }
    }

    /// Down flips to the next record, up goes back, and a tap pulls out the front one.
    private var dig: some Gesture {
        let frontArea = scene.frontArea
        return DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { drag in
                let start = dragStart ?? game.position.rounded()
                dragStart = start
                guard !Self.isTap(drag) else { return }
                let place = start + Double(drag.translation.height) / Self.flipDistance
                game.flip(to: reduceMotion ? place.rounded() : place)
            }
            .onEnded { drag in
                let start = dragStart ?? game.position.rounded()
                dragStart = nil
                if !Self.isTap(drag) {
                    settle(at: start + Double(drag.predictedEndTranslation.height) / Self.flipDistance)
                } else if frontArea.contains(drag.startLocation) {
                    game.pull()
                }
            }
    }

    private static func isTap(_ drag: DragGesture.Value) -> Bool {
        hypot(drag.translation.width, drag.translation.height) < tapDistance
    }

    /// Stops on the nearest record.
    private func settle(at place: Double) {
        dragStart = nil
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { game.flip(to: place.rounded()) }
    }

    // MARK: Text

    private var hud: some View {
        let layout = isLandscape
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        return HStack(alignment: .top) {
            layout {
                if let round = game.round, round.isTimed {
                    Text(Int(round.timeLeft.rounded(.up)).formattedDuration)
                        .glyphMotion(.pop, trigger: game.mistakes)
                        .accessibilityLabel("\(Int(round.timeLeft.rounded(.up))) seconds left")
                }
                Text("\(game.round?.found ?? 0) found")
            }
            .font(.headline.weight(.heavy))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.top, 8)
            Spacer(minLength: 0)
            Button { game.stop() } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End Game")
        }
        .padding(.leading, 16)
        .padding([.top, .trailing], 8)
        // Larger text would cover the pup.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Before the first round, then after each one.
    private var menu: some View {
        VStack(spacing: 8) {
            Text(game.lastScore.map { $0 == 1 ? "1 record found" : "\($0) records found" } ?? "Crate Dig")
                .font(.title.weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.7)
            Button {
                Task { await game.start(isTimed: !voiceOver) }
            } label: {
                Label(game.lastScore == nil ? "Play" : "Play Again", systemImage: "play.fill")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(settings.accentColor)
            .disabled(game.isLoading)
            .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: isLandscape ? 420 : 300)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular, in: .rect)
        // The card's height is limited.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var message: String {
        if game.isNewBest { return "That's your best score yet." }
        if game.lastScore != nil { return game.best > 0 ? "Your best is \(game.best)." : "The records move around each time." }
        let rules = voiceOver
            ? "Find the record the pup asks for. Swipe up or down to change record, and double-tap to pull it out. There's no time limit."
            : "Find the record the pup's clue comes from. Drag up or down to flip through the crate, and tap the front record to pull it out."
        return game.best > 0 ? "\(rules) Your best is \(game.best)." : rules
    }
}

// MARK: - Drawn covers

extension CrateRecord {
    /// They fill the crate when fewer than 12 different covers are saved.
    static let drawn: [CrateRecord] = [
        ferry, sunset, umbrellas, kite, radio, lemon, bus, hills, window, stars, bicycle, mountains,
    ]

    private static func ground(_ color: UInt32) -> StickerArt.Part {
        StickerArt.bar(0, 0, 100, 100, radius: 0, color)
    }

    private static let ferry = CrateRecord("a drawing of a ferry", [
        ground(0x20407a),
        StickerArt.dot(74, 26, 13, 0xf6e7b4),
        StickerArt.bar(0, 66, 100, 34, radius: 0, 0x14305f),
        StickerArt.fill("M18 60L82 60L72 74L28 74Z", 0xf2efe6),
        StickerArt.bar(36, 46, 28, 14, radius: 0, 0xe0653a),
        StickerArt.bar(44, 34, 8, 12, radius: 0, 0xf2efe6),
        StickerArt.line("M10 82L40 82M54 88L92 88M22 94L50 94", 0x6f9be0, 2.5),
    ])

    private static let sunset = CrateRecord("a drawing of a sunset", [
        ground(0xf08a3c),
        StickerArt.bar(0, 58, 100, 6, radius: 0, 0xd9582a),
        StickerArt.bar(0, 69, 100, 6, radius: 0, 0xb8431f),
        StickerArt.bar(0, 80, 100, 6, radius: 0, 0x8c2f1c),
        StickerArt.bar(0, 91, 100, 6, radius: 0, 0x5f1f1a),
        StickerArt.dot(50, 44, 24, 0xffe0a0),
    ])

    private static let umbrellas: CrateRecord = {
        let colors: [UInt32] = [0xffd45e, 0xf4f1e4, 0xff8e6b]
        var parts: [StickerArt.Part] = [ground(0x1d6b61)]
        for row in 0..<3 {
            for column in 0..<3 {
                let x = 22 + column * 30
                let y = 24 + row * 30
                let color = colors[((row * 3 + column) * 2 + row) % 3]
                // Almost a half circle.
                let top = "M\(x - 12) \(y)C\(x - 12) \(y - 16) \(x + 12) \(y - 16) \(x + 12) \(y)Z"
                parts.append(StickerArt.fill(top, color))
                parts.append(StickerArt.line("M\(x) \(y)L\(x) \(y + 8)", 0x0d3a35, 2))
            }
        }
        return CrateRecord("a drawing of umbrellas", parts)
    }()

    private static let kite = CrateRecord("a drawing of a kite", [
        ground(0xf5dfbe),
        StickerArt.fill("M62 10L86 42L58 66L36 34Z", 0xb5622f),
        StickerArt.fill("M62 10L58 66L36 34Z", 0x8a4b2c),
        StickerArt.line("M58 66Q46 78 54 84Q62 90 40 98", 0x8a4b2c, 2.5),
    ])

    private static let radio = CrateRecord("a drawing of a radio", [
        ground(0xe7b9a8),
        StickerArt.bar(14, 32, 72, 48, radius: 8, 0xa5313f),
        StickerArt.dot(36, 56, 15, 0xf7e7d6),
        StickerArt.dot(36, 56, 6, 0xa5313f),
        StickerArt.bar(58, 42, 20, 9, radius: 2, 0xf7e7d6),
        StickerArt.dot(62, 64, 4, 0xf7e7d6),
        StickerArt.dot(74, 64, 4, 0xf7e7d6),
        StickerArt.line("M30 32L60 12", 0x5d1820, 3),
    ])

    private static let lemon: CrateRecord = {
        var parts: [StickerArt.Part] = [
            ground(0xf6ecae),
            StickerArt.dot(50, 50, 36, 0xf2c81b),
            StickerArt.dot(50, 50, 30, 0xfff6c9),
        ]
        for slice in 0..<8 {
            let piece = StickerArt.fill("M50 50L43 25Q50 20 57 25Z", 0xf7d94c)
            parts.append(StickerArt.turned(piece, by: Double(slice) * 45))
        }
        return CrateRecord("a drawing of a lemon", parts)
    }()

    private static let bus = CrateRecord("a drawing of a bus", [
        ground(0x1a1745),
        StickerArt.bar(12, 30, 76, 44, radius: 8, 0xe8556d),
        StickerArt.bar(18, 38, 14, 14, radius: 3, 0xffe9a8),
        StickerArt.bar(36, 38, 14, 14, radius: 3, 0xffe9a8),
        StickerArt.bar(54, 38, 14, 14, radius: 3, 0xffe9a8),
        StickerArt.bar(72, 38, 12, 28, radius: 3, 0xffe9a8),
        StickerArt.dot(30, 76, 8, 0x0c0a26),
        StickerArt.dot(68, 76, 8, 0x0c0a26),
        StickerArt.dot(20, 14, 1.6, 0xffffff),
        StickerArt.dot(52, 18, 1.6, 0xffffff),
        StickerArt.dot(84, 12, 1.6, 0xffffff),
    ])

    private static let hills = CrateRecord("a drawing of green hills", [
        ground(0x12261a),
        StickerArt.dot(50, 108, 64, 0x2e6a34),
        StickerArt.dot(50, 108, 48, 0x4f9a3f),
        StickerArt.dot(50, 108, 32, 0x8ecb4d),
        StickerArt.line("M14 34L60 34M34 22L86 22M26 46L74 46", 0xff5fa2, 4),
    ])

    private static let window = CrateRecord("a drawing of a window", [
        ground(0xdfeaf0),
        StickerArt.bar(18, 12, 64, 76, radius: 4, 0x3a6f93),
        StickerArt.bar(24, 18, 24, 30, radius: 0, 0xa9d3e6),
        StickerArt.bar(52, 18, 24, 30, radius: 0, 0xa9d3e6),
        StickerArt.bar(24, 52, 24, 30, radius: 0, 0x78b1cd),
        StickerArt.bar(52, 52, 24, 30, radius: 0, 0x78b1cd),
        StickerArt.line("M24 70Q32 62 40 70Q48 78 56 70Q64 62 76 68", 0xffffff, 3),
    ])

    private static let stars = CrateRecord("a drawing of stars", [
        ground(0x5a2f7a),
        StickerArt.bar(34, 0, 32, 100, radius: 0, 0x3c1c56),
        StickerArt.star(50, 20, 9, 0xffd9f0),
        StickerArt.star(50, 50, 12, 0xffd9f0),
        StickerArt.star(50, 84, 8, 0xffd9f0),
        StickerArt.star(16, 34, 5, 0xffd9f0),
        StickerArt.star(84, 66, 6, 0xffd9f0),
    ])

    private static let bicycle = CrateRecord("a drawing of a bicycle", [
        ground(0xf2f0e6),
        StickerArt.dot(28, 64, 19.5, 0x256d8a),
        StickerArt.dot(28, 64, 14.5, 0xf2f0e6),
        StickerArt.dot(72, 64, 19.5, 0x256d8a),
        StickerArt.dot(72, 64, 14.5, 0xf2f0e6),
        StickerArt.line("M28 64L42 38L66 38L72 64M42 38L52 64L66 38M28 64L52 64M38 32L46 32M66 38L64 28L72 28", 0xe0653a, 4),
    ])

    private static let mountains = CrateRecord("a drawing of mountains", [
        ground(0xf3c4d6),
        StickerArt.fill("M0 100L0 62L26 34L50 60L70 42L100 70L100 100Z", 0x9b3f74),
        StickerArt.fill("M0 100L0 80L30 62L60 84L100 60L100 100Z", 0x5c2350),
        StickerArt.dot(76, 24, 10, 0xfff3c4),
    ])
}
