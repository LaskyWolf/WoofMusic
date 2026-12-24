//
//  BlurredArtworkBackdrop.swift
//  Trop
//

import SwiftUI

/// A heavily blurred copy of the artwork that fades down into the page,
/// behind the centred headers of the artist, playlist and album pages.
/// A page with a big cover shows that instead, sharp.
struct BlurredArtworkBackdrop: View {
    let url: String?
    @Environment(\.pageCover) private var cover
    static let height: CGFloat = 400
    /// Scrolled this far, any cover is out of sight.
    static let travel: CGFloat = 600
    /// Extra height above the header, so the blur reaches under the status
    /// bar and the navigation bar, and fills the pull-down overscroll.
    static let overflow: CGFloat = 300

    var body: some View {
        if let cover {
            AsyncImageView(url: url, contentMode: .fill)
                .overlay { AnimatedCoverView(query: cover.animated, shape: .square) }
                .frame(height: cover.height)
                .frame(maxWidth: .infinity)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 0.9)], startPoint: .top, endPoint: .bottom))
                .padding(.top, -cover.topInset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            blurred
        }
    }

    private var blurred: some View {
        AsyncImageView(url: url, contentMode: .fill)
            .frame(height: Self.height + Self.overflow)
            .frame(maxWidth: .infinity)
            .clipped()
            .blur(radius: 40, opaque: true)
            .tonedDownBackdrop()
            // Solid at the top, gone at the bottom, so the songs sit on the plain page.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            .padding(.top, -Self.overflow)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The spacing and blurred cover shared by the detail page headers.
    /// In landscape the side header's page-wide blur replaces the header's own.
    func detailHeaderBackdrop(url: String?) -> some View {
        modifier(DetailHeaderBackdrop(url: url))
    }

    /// Goes on a `List` that starts with a header card. Inside a row, the blurred cover would
    /// draw over the rows next to it, so it goes behind the list and moves with it.
    func scrollingBackdrop(url: String?) -> some View {
        modifier(ScrollingBackdrop(url: url))
    }

    /// On a phone in landscape (compact height) the page's header stays in a
    /// left column while the list scrolls beside it, over one blurred cover
    /// that reaches every edge. The page then leaves the header out of its list.
    func detailSideHeader<Header: View>(url: String?, @ViewBuilder header: () -> Header) -> some View {
        modifier(DetailSideHeader(url: url, header: header()))
    }
}

private struct DetailHeaderBackdrop: ViewModifier {
    let url: String?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                if verticalSizeClass != .compact {
                    BlurredArtworkBackdrop(url: url)
                        // Under the notch side too, with no black bars.
                        .ignoresSafeArea(edges: .horizontal)
                }
            }
    }
}

private struct ScrollingBackdrop: ViewModifier {
    let url: String?
    @State private var scrolled: CGFloat = 0
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                min(geometry.contentOffset.y + geometry.contentInsets.top, BlurredArtworkBackdrop.travel)
            } action: { _, offset in
                scrolled = offset
            }
            .background(alignment: .top) {
                // Nothing to blur until the page has loaded.
                if verticalSizeClass != .compact, url != nil {
                    BlurredArtworkBackdrop(url: url)
                        .offset(y: -scrolled)
                        // Under the notch side too, with no black bars.
                        .ignoresSafeArea(edges: .horizontal)
                }
            }
    }
}

private struct DetailSideHeader<Header: View>: ViewModifier {
    let url: String?
    let header: Header
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        if verticalSizeClass == .compact {
            content
                .safeAreaInset(edge: .leading, spacing: 0) {
                    ScrollView {
                        header
                            .controlSize(.large)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .containerRelativeFrame(.horizontal) { width, _ in width * 0.45 }
                }
                .background {
                    Color.clear
                        .overlay { AsyncImageView(url: url, contentMode: .fill) }
                        .clipped()
                        .blur(radius: 40, opaque: true)
                        .tonedDownBackdrop()
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            content
        }
    }
}
