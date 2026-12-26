//
//  DragEdgeScroller.swift
//  Trop
//

import UIKit

/// Keeps a list scrolling while a row is dragged past its top or bottom edge. The list's own scrolling
/// stops there, because a bar or a header is under the finger instead of the list.
@MainActor
final class DragEdgeScroller: NSObject {
    private weak var list: UICollectionView?
    private weak var session: UIDragSession?
    private var link: CADisplayLink?
    /// Where the last step left the list. Somewhere else means the list is scrolling on its own.
    private var lastOffset: CGFloat?

    func start(_ list: UICollectionView, _ session: UIDragSession) {
        stop()
        self.list = list
        self.session = session
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastOffset = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let list, let session, list.window != nil else { return stop() }
        step(list, fingerY: session.location(in: list).y - list.bounds.minY, seconds: link.targetTimestamp - link.timestamp)
    }

    /// `fingerY` counts from the list's top edge on screen.
    func step(_ list: UICollectionView, fingerY: CGFloat, seconds: CGFloat) {
        let offset = list.contentOffset.y
        defer { lastOffset = list.contentOffset.y }
        if let lastOffset, abs(lastOffset - offset) > 0.5 { return }
        let inset = list.adjustedContentInset
        let speed = Self.speed(fingerY: fingerY, top: inset.top, bottom: list.bounds.height - inset.bottom)
        guard speed != 0 else { return }
        let highest = -inset.top
        let lowest = max(highest, list.contentSize.height + inset.bottom - list.bounds.height)
        let target = min(max(offset + speed * seconds, highest), lowest)
        guard target != offset else { return }
        list.contentOffset.y = target
        // New rows can correct the offset: take that in now, or the next step would think the list moved on its own.
        list.layoutIfNeeded()
    }

    /// Points a second, negative towards the top: faster the further the finger is past the edge.
    static func speed(fingerY: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
        let past = fingerY < top ? fingerY - top : max(fingerY - bottom, 0)
        guard past != 0 else { return 0 }
        return (past < 0 ? -1 : 1) * min(500 + abs(past) * 10, 1500)
    }
}
