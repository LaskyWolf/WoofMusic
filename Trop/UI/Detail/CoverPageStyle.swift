//
//  CoverPageStyle.swift
//  Trop
//

import CoreText
import Nuke
import SwiftUI

extension EnvironmentValues {
    /// The colours of the page this view is on. Nil on pages without a cover of their own.
    @Entry var pageLook: PageLook?
    /// The font of the page's title. Nil for the app's own.
    @Entry var pageTitleFont: TitleFont?
}

extension CoverPalette.RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

extension TitleFont {
    private static let baseSize: CGFloat = 22

    /// Sized so its letters are about as wide as the app's own bold ones.
    var font: Font {
        let sample = "Hamburgefonstiv" as NSString
        let width = { (font: UIFont) in sample.size(withAttributes: [.font: font]).width }
        guard let own = UIFont(name: rawValue, size: Self.baseSize) else { return .title3.bold() }
        let ratio = width(.systemFont(ofSize: Self.baseSize, weight: .bold)) / width(own)
        return .custom(rawValue, size: Self.baseSize * min(max(ratio, 0.6), 1.5), relativeTo: .title3)
    }

    /// Whether the font has every letter of `text`. Emoji and symbols come from the system in any font.
    func canWrite(_ text: String) -> Bool {
        var letters = Array(String(String.UnicodeScalarView(text.unicodeScalars.filter(\.properties.isAlphabetic))).utf16)
        guard !letters.isEmpty else { return true }
        var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        return CTFontGetGlyphsForCharacters(CTFontCreateWithName(rawValue as CFString, Self.baseSize, nil), &letters, &glyphs, letters.count)
    }
}

extension View {
    /// Paints an album, playlist or artist page in its cover's colours, and picks its title's font.
    /// Goes last, around the page and its toolbar. `artist` gives the genre.
    func coverPageStyle(id: String, url: String?, title: String?, artist: String?) -> some View {
        modifier(CoverPageStyle(id: id, url: url, title: title, artist: artist))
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
    let artist: String?
    @Environment(\.colorScheme) private var colorScheme
    @State private var tones: CoverTones?
    @State private var titleFont: TitleFont?

    private struct Page: Equatable {
        let url, title, artist: String?
    }

    func body(content: Content) -> some View {
        let settings = SettingsStore.shared
        let look = settings.coverPages ? (tones ?? CoverTonesCache.shared.known(url)).map { PageLook($0, dark: colorScheme == .dark) } : nil
        content
            .environment(\.pageLook, look)
            .environment(\.pageTitleFont, settings.coverPages ? titleFont : nil)
            .foregroundStyle(look?.ink.color ?? .primary, look?.softInk.color ?? .secondary)
            .tint(look?.accent.color ?? settings.accentColor)
            .background { (look?.ground.color ?? .clear).ignoresSafeArea() }
            .animation(.easeInOut(duration: 0.35), value: look)
            .animation(.easeInOut(duration: 0.35), value: titleFont)
            .task(id: Page(url: url, title: title, artist: artist)) { await load() }
    }

    private func load() async {
        guard let title, SettingsStore.shared.coverPages else { return }
        let tones = await CoverTonesCache.shared.tones(of: url)
        guard !Task.isCancelled else { return }
        self.tones = tones
        var genres: [String] = []
        if let artist { genres = await ArtistKindService.shared.genres(for: artist) }
        guard !Task.isCancelled else { return }
        let font = TitleFont.pick(id: id, title: title, genres: genres, isVivid: (tones?.accent.saturation ?? 0) > 0.5)
        titleFont = font.canWrite(title) ? font : nil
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
