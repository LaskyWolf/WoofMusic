//
//  PupTag.swift
//  Trop
//

import SwiftUI

/// The name tag on the pup's collar. Close up, it carries the sync code.
struct PupTag: View {
    enum Content: Equatable {
        case paw, making, missing
        case code(String)
    }

    let content: Content
    /// Stamps the tag.
    let isSaved: Bool

    static let size = CGSize(width: 260, height: 264)
    /// Where it hangs from the collar.
    static let hook = CGPoint(x: 130, y: 8)
    static let hookAnchor = UnitPoint(x: hook.x / size.width, y: hook.y / size.height)
    private static let ink = Color(hex: 0x1e2619)

    var body: some View {
        ZStack {
            metal
                .compositingGroup()
                .shadow(color: .black.opacity(0.24), radius: 7, y: 7)
            face
                .foregroundStyle(Self.ink)
                .position(x: 130, y: 150)
            stamp
                .position(x: 244, y: 236)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHidden(content == .paw)
    }

    private var metal: some View {
        ZStack {
            Circle().fill(.white).frame(width: 243, height: 243).position(x: 130, y: 146)
            Circle().fill(PupShape.gold).frame(width: 228, height: 228).position(x: 130, y: 146)
            Circle().stroke(Color(hex: 0xc08a17), lineWidth: 3).frame(width: 210, height: 210).position(x: 130, y: 146)
            Circle().fill(Color(hex: 0x8a5f08)).frame(width: 16, height: 16).position(x: 130, y: 56)
            Ellipse().stroke(.white, lineWidth: 15).frame(width: 30, height: 48).position(x: 130, y: 32)
            Ellipse().stroke(Color(hex: 0xa9b4c0), lineWidth: 8).frame(width: 30, height: 48).position(x: 130, y: 32)
        }
    }

    @ViewBuilder
    private var face: some View {
        switch content {
        case .paw:
            PawPrint().frame(width: 128, height: 121.6)
        case .making:
            ProgressView().controlSize(.large).tint(Self.ink)
        case .missing:
            Text("No code yet").font(.system(size: 22, weight: .bold))
        case .code(let code):
            // Two groups on each line. The tag is a drawing, so its size doesn't follow the text size; Settings has the code too.
            Text(verbatim: "\(code.prefix(9))\n\(code.suffix(9))")
                .font(.bricolage(fixedSize: 31))
                .monospacedDigit()
                .tracking(0.5)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(width: 204)
        }
    }

    private var stamp: some View {
        Text("Saved")
            .font(.bricolage(fixedSize: 20))
            .foregroundStyle(.white)
            .frame(width: 92, height: 92)
            .background(Color(hex: 0x1f4fd8), in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: 6) }
            .shadow(color: .black.opacity(0.2), radius: 4, y: 4)
            .rotationEffect(.degrees(isSaved ? 10 : 30))
            .scaleEffect(isSaved ? 1 : 1.7)
            .opacity(isSaved ? 1 : 0)
    }

    private var spoken: String {
        switch content {
        case .paw: ""
        case .making: "Making your code"
        case .missing: "No code yet"
        case .code(let code): SyncCode.spoken(code)
        }
    }
}

/// The paw on the tag, in a box of 20 by 19 that starts at (2, 2).
private struct PawPrint: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addPath(pad(12, 16.2, 5.6, 4.6))
        path.addPath(pad(4.6, 10, 2.2, 2.9, degrees: -20))
        path.addPath(pad(9.2, 5.6, 2.3, 3))
        path.addPath(pad(14.8, 5.6, 2.3, 3))
        path.addPath(pad(19.4, 10, 2.2, 2.9, degrees: 20))
        return path
            .applying(CGAffineTransform(translationX: -2, y: -2))
            .applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 19))
    }

    private func pad(_ x: CGFloat, _ y: CGFloat, _ radiusX: CGFloat, _ radiusY: CGFloat, degrees: CGFloat = 0) -> Path {
        Path(ellipseIn: CGRect(x: -radiusX, y: -radiusY, width: radiusX * 2, height: radiusY * 2))
            .applying(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .applying(CGAffineTransform(translationX: x, y: y))
    }
}
