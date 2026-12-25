//
//  CoverPageStyle.swift
//  Trop
//

import Nuke
import SwiftUI

extension EnvironmentValues {
    /// The colours of the page this view is on. Nil on pages without a cover of their own.
    @Entry var pageLook: PageLook?
    /// The font of the page's title. Nil for the app's own.
    @Entry var pageTitleFont: TitleStyle?
    /// The big cover at the top of an album or artist page. Nil where the header shows a small one.
    @Entry var pageCover: PageCover?
}

/// A cover from edge to edge under the navigation bar, which melts into the page.
struct PageCover: Equatable {
    let height: CGFloat
    /// The status bar and the navigation bar, which the cover reaches under.
    let topInset: CGFloat
    let animated: AnimatedCoverQuery?

    /// Where the header's text starts, below the visible part of the cover.
    var textTop: CGFloat { max(0, height * 0.86 - topInset) }
    /// How far the page scrolls before the cover and the title are gone.
    var scrollAway: CGFloat { height - topInset }
}

extension CoverPalette.RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

extension View {
    /// Paints a page in its cover's colours, and picks its title's font.
    /// Goes last, around the page and its toolbar. The title is nil until the page has loaded;
    /// `facts` then says what the font is picked from.
    func coverPageStyle(
        id: String, url: String?, title: String?, hasBigCover: Bool = false, animatedCover: AnimatedCoverQuery? = nil,
        facts: @escaping (String) -> PageFacts
    ) -> some View {
        modifier(CoverPageStyle(id: id, url: url, title: title, hasBigCover: hasBigCover, animatedCover: animatedCover, facts: facts))
    }

    /// The page's text colour, or the system's on a page without a look.
    func pageInk(soft: Bool = false) -> some View {
        modifier(PageInk(soft: soft))
    }

    /// Keeps text readable over a blurred cover.
    func tonedDownBackdrop() -> some View {
        modifier(TonedDownBackdrop())
    }
}

/// The page's background colour, or `fallback` on a page without a look.
struct PageGround: View {
    let fallback: Color
    @Environment(\.pageLook) private var look

    var body: some View { look?.ground.color ?? fallback }
}

private struct PageInk: ViewModifier {
    let soft: Bool
    @Environment(\.pageLook) private var look

    func body(content: Content) -> some View {
        content.foregroundColor(soft ? look?.softInk.color ?? .secondary : look?.ink.color ?? .primary)
    }
}

private struct TonedDownBackdrop: ViewModifier {
    @Environment(\.pageLook) private var look

    func body(content: Content) -> some View {
        content
            .colorMultiply(Color(white: look?.backdropBrightness ?? 1))
            .opacity(look?.backdropOpacity ?? 0.7)
    }
}

private struct CoverPageStyle: ViewModifier {
    let id: String
    let url: String?
    let title: String?
    let hasBigCover: Bool
    let animatedCover: AnimatedCoverQuery?
    let facts: (String) -> PageFacts
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var space: Space?
    @State private var tones: CoverTones?

    /// On an iPad the cover stops here instead of filling the screen.
    private static let maxCoverHeight: CGFloat = 520

    private struct Page: Equatable {
        let url, title: String?
        let hasTitleFont: Bool
    }

    private struct Space: Equatable {
        let width, topInset: CGFloat
    }

    private var cover: PageCover? {
        guard hasBigCover, SettingsStore.shared.coverPages, url != nil, verticalSizeClass != .compact, let space else { return nil }
        return PageCover(height: min(space.width, Self.maxCoverHeight), topInset: space.topInset, animated: animatedCover)
    }

    func body(content: Content) -> some View {
        let settings = SettingsStore.shared
        let look = settings.coverPages ? (tones ?? CoverTonesCache.shared.known(url)).map { PageLook($0, dark: colorScheme == .dark) } : nil
        let titleFont = settings.titleFonts ? PageFonts.shared.style(of: id) : nil
        content
            .environment(\.pageLook, look)
            .environment(\.pageTitleFont, titleFont)
            .environment(\.pageCover, cover)
            .onGeometryChange(for: Space.self) { Space(width: $0.size.width, topInset: $0.safeAreaInsets.top) } action: { space = $0 }
            .foregroundStyle(look?.ink.color ?? .primary, look?.softInk.color ?? .secondary)
            .tint(look?.accent.color ?? settings.accentColor)
            .background { (look?.ground.color ?? .clear).ignoresSafeArea() }
            .animation(.easeInOut(duration: 0.35), value: look)
            .animation(.easeInOut(duration: 0.35), value: titleFont)
            .task(id: Page(url: url, title: title, hasTitleFont: settings.titleFonts)) { await load() }
    }

    private func load() async {
        let settings = SettingsStore.shared
        guard let title else { return }
        if settings.titleFonts {
            var facts = self.facts(title)
            // It doesn't wait for the cover: the title must not change its font while it's read.
            facts.isVivid = CoverTonesCache.shared.known(url).map { $0.accent.saturation > 0.5 }
            await PageFonts.shared.pick(for: id, from: facts)
        }
        guard settings.coverPages else { return }
        var tones = CoverTones.noCover
        if url != nil { tones = await CoverTonesCache.shared.tones(of: url) }
        guard !Task.isCancelled else { return }
        self.tones = tones
    }
}

/// The colours of the covers seen since the app opened, so a page opens in its colours the second time.
@MainActor
private final class CoverTonesCache {
    static let shared = CoverTonesCache()
    private var tones: [String: CoverTones] = [:]

    func known(_ url: String?) -> CoverTones? { url.flatMap { tones[$0] } }

    func tones(of url: String?) async -> CoverTones? {
        guard let url else { return nil }
        if let known = tones[url] { return known }
        guard let address = AsyncImageView.imageURL(for: url, displaySize: CGSize(width: 120, height: 120)),
              let image = try? await ImagePipeline.shared.image(for: ImageRequest(url: address)) else { return nil }
        let found = await Task.detached(priority: .userInitiated) {
            image.centerCroppedSquare().tinyPixels().flatMap(CoverTones.init(rgba:))
        }.value
        tones[url] = found
        return found
    }
}
