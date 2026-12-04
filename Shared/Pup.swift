//
//  Pup.swift
//  Compiled into both targets: the app (Trop) and the widget extension (WoofWidgets).
//

import SwiftUI

enum PupPose {
    case idle, wag, happy, sad
}

/// HowlStore's pup as a sticker: the same shapes, colours, joints and wag as its Pup.qml and PupHead.qml.
struct PupView: View {
    let pose: PupPose
    /// Extra turn of the head, so it can stay level while the body leans.
    var headTurn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 5 points for each of HowlStore's units, in its box of 114 by 80.
    static let size = CGSize(width: 570, height: 400)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            PupDrawing(
                time: reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate,
                wagsFast: pose == .wag || pose == .happy,
                tilts: pose == .wag ? 1 : 0,
                sadness: pose == .sad ? 1 : 0,
                mouth: pose == .happy ? 1 : 0,
                headTurn: headTurn
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: pose)
        }
        .shadow(color: .black.opacity(0.18), radius: 8, y: 8)
        .accessibilityHidden(true)
    }
}

private struct PupDrawing: View, Animatable {
    /// Moves the tail and tilts the head. Nil holds them still.
    let time: TimeInterval?
    let wagsFast: Bool
    // From 0 to 1, so a new pose blends in.
    var tilts: Double
    var sadness: Double
    var mouth: Double
    var headTurn: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(tilts, sadness), AnimatablePair(mouth, headTurn)) }
        set {
            tilts = newValue.first.first
            sadness = newValue.first.second
            mouth = newValue.second.first
            headTurn = newValue.second.second
        }
    }

    private static let unit: CGFloat = 5
    /// HowlStore's box starts this far above zero.
    private static let top: CGFloat = 6
    /// Room around the box, in units, for a drooping tail and turned ears. A Canvas cuts off what's outside it.
    private static let margin: CGFloat = 10

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: Self.unit, y: Self.unit)
            context.translateBy(x: Self.margin, y: Self.margin + Self.top)
            // Every part is drawn white and a bit bigger first, so the sticker's edge follows each move.
            PupBrush(context: context, isEdge: true).draw(stance)
            PupBrush(context: context).draw(stance)
        }
        .frame(width: PupView.size.width + 2 * Self.margin * Self.unit, height: PupView.size.height + 2 * Self.margin * Self.unit)
        .frame(width: PupView.size.width, height: PupView.size.height)
    }

    private var stance: PupStance {
        var stance = PupStance()
        stance.head.hasTag = false
        stance.head.mouth = mouth
        stance.headTurn = tilt * tilts + headTurn
        if let time { stance.tail = PupStance.wag(at: time, isFast: wagsFast) }
        stance.sadden(by: sadness)
        return stance
    }

    /// Every 1.8 s the head leans 10° back, then returns.
    private var tilt: Double {
        guard let time else { return 0 }
        let moment = time.truncatingRemainder(dividingBy: 1.8)
        let lean = moment < 1.08 ? 0 : moment < 1.35 ? (moment - 1.08) / 0.27 : (1.8 - moment) / 0.45
        return -10 * lean * lean * (3 - 2 * lean)
    }
}

enum PupEye {
    case open, shut
}

/// The head from the side. Ear turns are in degrees.
struct PupHead {
    var eye = PupEye.open
    /// From 0, closed, to 1, open.
    var mouth = 0.0
    var farEar = 0.0
    var nearEar = 0.0
    /// The small tag on the collar. The welcome hangs its own big one there.
    var hasTag = true
}

/// How the standing pup holds each part. Turns are in degrees, around HowlStore's joints.
struct PupStance {
    var head = PupHead()
    var headTurn = 0.0
    var headDrop = 0.0
    var tail = 0.0

    /// HowlStore's wag: from -16° to 14°, in 0.15 s when it's fast and 0.6 s otherwise.
    static func wag(at time: TimeInterval, isFast: Bool) -> Double {
        -1 - 15 * cos(.pi * time / (isFast ? 0.15 : 0.6))
    }

    /// Blends in HowlStore's sad pose, from 0 to 1: the head, ears and tail droop.
    mutating func sadden(by sadness: Double) {
        headTurn += 18 * sadness
        headDrop += 2 * sadness
        tail += (-72 - tail) * sadness
        head.farEar += (-40 - head.farEar) * sadness
        head.nearEar += (-50 - head.nearEar) * sadness
    }
}

/// Paints one part at a time: in its own colour, or in white and `edge` / 2 bigger all round for the sticker's edge.
struct PupBrush {
    static let pupEdge: CGFloat = 4

    var context: GraphicsContext
    var isEdge = false
    var edge = PupBrush.pupEdge

    func fill(_ path: Path, _ color: Color) {
        context.fill(path, with: .color(isEdge ? .white : color))
        if isEdge { stroke(path, .white, width: edge) }
    }

    func oval(_ x: CGFloat, _ y: CGFloat, _ radiusX: CGFloat, _ radiusY: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: x - radiusX, y: y - radiusY, width: radiusX * 2, height: radiusY * 2)), color)
    }

    func line(_ path: Path, _ color: Color, width: CGFloat) {
        stroke(path, isEdge ? .white : color, width: isEdge ? width + edge : width)
    }

    /// The pup on its feet, 71 units down, facing right.
    func draw(_ stance: PupStance) {
        bentLeg(at: 37, isFar: true)
        leg(at: 77, isFar: true)
        turned(stance.tail, around: CGPoint(x: 24, y: 38)).line(PupShape.tail, PupShape.body, width: 6.5)
        fill(PupShape.torso, PupShape.body)
        oval(83, 47, 6.5, 8, PupShape.cream)
        moved(x: 84, y: 33 + stance.headDrop)
            .turned(stance.headTurn, around: CGPoint(x: 0, y: 2.6))
            .draw(stance.head)
        bentLeg(at: 30, isFar: false)
        leg(at: 70, isFar: false)
    }

    /// The pup curled up asleep on the ground, 74 units down, from HowlStore's SleepyPup.qml. Breathing is up to the caller.
    func drawAsleep(hasTag: Bool = true) {
        line(PupShape.curledTail, PupShape.body, width: 6.5)
        line(PupShape.curledBody, PupShape.body, width: 24)
        line(PupShape.curledLeg, PupShape.body, width: 9)
        turned(-20, around: CGPoint(x: 44, y: 61.5)).oval(44, 61.5, 7, 3.6, PupShape.cream)
        oval(104, 66.5, 7, 4, PupShape.cream)
        moved(x: 86, y: 60).turned(10, around: .zero).draw(PupHead(eye: .shut, hasTag: hasTag))
    }

    /// Here (0, 0) is the neck.
    private func draw(_ head: PupHead) {
        turned(head.farEar, around: CGPoint(x: 11.25, y: -14)).fill(PupShape.farEar, PupShape.dark)
        oval(4, -11, 13, 12, PupShape.body)
        let nearEar = turned(head.nearEar, around: CGPoint(x: 0.5, y: -15))
        nearEar.fill(PupShape.nearEar, PupShape.body)
        nearEar.fill(PupShape.innerEar, PupShape.pink)
        oval(16, -6, 9, 6.5, PupShape.cream)
        if head.mouth > 0 {
            let open = faded(head.mouth)
            open.fill(PupShape.openMouth, PupShape.mouth)
            open.oval(18.5, 1.8, 2.4, 1.6, PupShape.tongue)
        }
        oval(24, -8.5, 3.4, 2.6, PupShape.nose)
        line(PupShape.smile, PupShape.nose, width: 1.6)
        draw(head.eye, at: 8.5)
        line(PupShape.collar, PupShape.red, width: 4)
        if head.hasTag { oval(1, 4.5, 2.6, 2.6, PupShape.gold) }
    }

    /// The standing body from the front, with its collar. `drawFrontFace` goes over it.
    /// (0, 0) is the neck, and its feet are 38 units down.
    func drawFrontBody() {
        line(PupShape.frontTail, PupShape.body, width: 6.5)
        let halves = [self, flipped()]
        for half in halves { half.frontLeg(at: -12.5, isFar: true) }
        fill(PupShape.frontTorso, PupShape.body)
        for half in halves { half.frontLeg(at: -7, isFar: false) }
        oval(0, 12, 7, 9, PupShape.cream)
        drawFrontCollar()
    }

    /// The neck and the collar, a ring all the way around it. The head hides the back.
    func drawFrontCollar() {
        fill(PupShape.frontCollar, PupShape.body)
        line(PupShape.frontCollar, PupShape.red, width: 4)
        oval(0, 7.8, 2.6, 2.6, PupShape.gold)
    }

    /// The head from the front: smiling, or frowning with its ears folded down. It goes over the collar.
    /// (0, 0) is the neck, and the middle of the face is 11 units above it.
    func drawFrontFace(isSad: Bool = false) {
        let earTurn: Double = isSad ? 64 : 0
        for half in [self, flipped()] {
            let ear = half.moved(x: -7.2, y: 1.4).turned(-9 - earTurn, around: CGPoint(x: 0.5, y: -15))
            ear.fill(PupShape.nearEar, PupShape.body)
            // Rounds the ear's corners, which show when the face is big.
            ear.line(PupShape.nearEar, PupShape.body, width: 1.4)
            ear.fill(PupShape.innerEar, PupShape.pink)
        }
        oval(0, -11, 15.5, 12.5, PupShape.body)
        let face = moved(x: 0, y: isSad ? 2.4 : 0)
        face.oval(0, -4.4, 9.5, 6.2, PupShape.cream)
        face.draw(.open, at: -8.2)
        face.draw(.open, at: 8.2)
        if isSad {
            face.line(PupShape.frontFrown, PupShape.nose, width: 1.4)
        } else {
            face.fill(PupShape.frontOpenMouth, PupShape.mouth)
            face.oval(0, 0.3, 2.2, 1.4, PupShape.tongue)
            face.line(PupShape.frontMouth, PupShape.nose, width: 1.4)
        }
        face.oval(0, -8.7, 3.6, 2.6, PupShape.nose)
    }

    private func draw(_ eye: PupEye, at x: CGFloat) {
        let brush = moved(x: x, y: -14)
        switch eye {
        case .open:
            brush.oval(0, 0, 2.5, 2.5, PupShape.nose)
            brush.oval(0.9, -0.9, 0.9, 0.9, .white)
        case .shut: brush.line(PupShape.shutEye, PupShape.nose, width: 1.6)
        }
    }

    private func leg(at x: CGFloat, isFar: Bool) {
        fill(Path(roundedRect: CGRect(x: x, y: 47, width: 8.5, height: 20), cornerRadius: 4.25), isFar ? PupShape.dark : PupShape.body)
        oval(x + 6.5, 67.5, 6.5, 3.6, isFar ? PupShape.dark : PupShape.cream)
    }

    /// Here `x` is the middle of the leg.
    private func frontLeg(at x: CGFloat, isFar: Bool) {
        fill(Path(roundedRect: CGRect(x: x - 4.25, y: 14, width: 8.5, height: 20), cornerRadius: 4.25), isFar ? PupShape.dark : PupShape.body)
        oval(x, 34.5, 5.6, 3.6, isFar ? PupShape.dark : PupShape.cream)
    }

    private func bentLeg(at x: CGFloat, isFar: Bool) {
        var path = Path()
        path.move(to: CGPoint(x: x + 4, y: 46))
        path.addLine(to: CGPoint(x: x - 2, y: 57))
        path.addLine(to: CGPoint(x: x + 2, y: 66))
        line(path, isFar ? PupShape.dark : PupShape.body, width: 8.5)
        oval(x + 6, 67.5, 6.5, 3.6, isFar ? PupShape.dark : PupShape.cream)
    }

    // These change a copy, so the parts drawn next stay where they are.

    func moved(x: CGFloat, y: CGFloat) -> PupBrush {
        var copy = self
        copy.context.translateBy(x: x, y: y)
        return copy
    }

    func turned(_ degrees: Double, around joint: CGPoint) -> PupBrush {
        var copy = self
        copy.context.translateBy(x: joint.x, y: joint.y)
        copy.context.rotate(by: .degrees(degrees))
        copy.context.translateBy(x: -joint.x, y: -joint.y)
        return copy
    }

    private func flipped() -> PupBrush {
        var copy = self
        copy.context.scaleBy(x: -1, y: 1)
        return copy
    }

    private func faded(_ opacity: Double) -> PupBrush {
        var copy = self
        copy.context.opacity = opacity
        return copy
    }

    private func stroke(_ path: Path, _ color: Color, width: CGFloat) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

/// HowlStore's colours, and its paths with the spaces around each letter removed.
/// HowlStore has no front view, so it's drawn to match.
enum PupShape {
    static let body = Color(hex: 0x62d946)
    static let dark = Color(hex: 0x3a9c2d)
    static let cream = Color(hex: 0xf4f1e4)
    static let nose = Color(hex: 0x1e2619)
    static let red = Color(hex: 0xe0453a)
    static let pink = Color(hex: 0xf2a99f)
    static let gold = Color(hex: 0xf5c542)
    static let mouth = Color(hex: 0x7a1f1f)
    static let tongue = Color(hex: 0xf2849a)

    static let tail = path("M24 38C14 36 9 26 11 15")
    static let torso = path("M20 42C20 31 30 28 44 29L70 29C82 29 90 35 90 44C90 53 83 57 72 57L34 57C25 57 20 51 20 42Z")
    static let farEar = path("M15.5-17L11-30Q9-31.5 7.5-28.5L7-14Z")
    static let nearEar = path("M-7-15L-4.5-35Q-1.5-37.5 1-34.5L8-19Z")
    static let innerEar = path("M-3.5-18L-2.2-31L4-20Z")
    static let openMouth = path("M14-2Q18.5 6 23-2Z")
    static let smile = path("M15-1.5Q18.5 1 22-1.5")
    static let collar = path("M-9-1Q0 5 9 1")

    static let curledTail = path("M16 62C10 72 30 74 48 72")
    static let curledBody = path("M28 62C30 42 92 42 94 60")
    static let curledLeg = path("M66 58L100 66.5")

    // Around the middle of the eye.
    static let shutEye = path("M-3.5 1Q-0.5 3.5 2.5 1")

    static let frontTail = path("M-8 21C-12 20-15.5 15-15.5 7")
    static let frontTorso = path("M-9-2C-13 5-15 12-14.5 18C-14 24-9 26 0 26C9 26 14 24 14.5 18C15 12 13 5 9-2Z")
    static let frontCollar = Path(ellipseIn: CGRect(x: -11.5, y: -7.6, width: 23, height: 11.2))
    /// A short line down from the nose, then a curve to each side.
    static let frontMouth = path("M0-6.5L0-3.2M-5-3.2Q-2.6-0.6 0-3.2Q2.6-0.6 5-3.2")
    static let frontOpenMouth = path("M-4-2.5Q0 6.5 4-2.5Z")
    static let frontFrown = path("M-3.4-1Q0-4.4 3.4-1")

    /// Reads the only SVG commands these paths use: M, L, Q, C and Z. SwiftUI can't read SVG paths itself.
    static func path(_ commands: String) -> Path {
        let scanner = Scanner(string: commands)
        var path = Path()
        func point() -> CGPoint {
            let x = scanner.scanDouble() ?? 0
            let y = scanner.scanDouble() ?? 0
            return CGPoint(x: x, y: y)
        }
        while let command = scanner.scanCharacter() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "Q":
                let control = point()
                path.addQuadCurve(to: point(), control: control)
            case "C":
                let control1 = point()
                let control2 = point()
                path.addCurve(to: point(), control1: control1, control2: control2)
            case "Z": path.closeSubpath()
            default: assertionFailure("Unknown path command \(command)")
            }
        }
        return path
    }
}
