//
//  AsyncImageView.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import Nuke
import SwiftUI

struct AsyncImageView: View {
    let url: String?
    /// The song this cover belongs to. A downloaded song shows its saved cover.
    var videoId: String?
    var contentMode: ContentMode = .fill
    @Environment(\.displayScale) private var displayScale
    @State private var loadedImage: UIImage?

    private var source: String? { DownloadCovers.shared.address(for: videoId, url: url) }

    var body: some View {
        let source = source
        GeometryReader { geometry in
            let request = imageRequest(targetSize: geometry.size, scale: displayScale)
            Group {
                // A memory-cache hit shows at once, so scrolling back doesn't flash the placeholder.
                // The same artwork already shown at another size (a library row, a
                // grid tile) stands in until this size loads, so headers open with art.
                if let image = request.flatMap({ Self.cachedImage(for: $0) }) ?? loadedImage ?? Self.anySizeImage(for: source) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .center)
                        .clipped()
                } else {
                    placeholderView
                }
            }
            .task(id: source) {
                await loadImage(request)
            }
        }
    }

    private static func cachedImage(for request: ImageRequest) -> UIImage? {
        ImagePipeline.shared.cache.cachedImage(for: request, caches: .memory)?.image
    }

    /// Last image loaded for each artwork, whatever size it was requested at.
    /// Nuke keys its memory cache by URL and resize processor, so the same
    /// cover at 60pt and at 115pt are two entries; this one ignores the size.
    /// NSCache evicts on memory pressure.
    private static let anySizeCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    /// Size-free key: CDN URLs differ only in their `w<N>-h<N>` part.
    private static func anySizeKey(for url: String) -> NSString {
        normalizeThumbnailURL(url, pixels: 0) as NSString
    }

    private static func anySizeImage(for url: String?) -> UIImage? {
        url.flatMap { anySizeCache.object(forKey: anySizeKey(for: $0)) }
    }

    private static func rememberAnySize(_ image: UIImage, for url: String?) {
        guard let url else { return }
        anySizeCache.setObject(image, forKey: anySizeKey(for: url))
    }

    /// Loads a cover ahead of time, so a square view of this side shows it at once.
    /// Returns when the cover is in the cache or its load failed.
    static func preload(_ url: String, side: CGFloat, scale: CGFloat) async {
        let targetSize = CGSize(width: side, height: side)
        guard let request = AsyncImageView(url: url).imageRequest(targetSize: targetSize, scale: scale) else { return }
        if let image = try? await ImagePipeline.shared.image(for: request) {
            rememberAnySize(image, for: url)
        }
    }

    private func imageRequest(targetSize: CGSize, scale: CGFloat) -> ImageRequest? {
        guard let urlString = source else { return nil }
        // Zero-size layout passes would otherwise make degenerate cache requests.
        let fallbackPixels: CGFloat = 120 * scale
        let displaySize = targetSize.width > 0 && targetSize.height > 0
            ? CGSize(width: targetSize.width * scale, height: targetSize.height * scale)
            : CGSize(width: fallbackPixels, height: fallbackPixels)
        let imageURL: URL
        if let file = LocalPlaylistCover.fileURL(for: urlString) {
            // Each saved cover gets a new file name, so caching by URL never goes stale.
            imageURL = file
        } else if let file = URL(string: urlString), file.isFileURL {
            imageURL = file
        } else {
            // Request the ladder rung covering this surface (BitChord-style),
            // so rows, cards and headers each share one cache entry.
            let rung = ArtworkURLs.rung(for: max(displaySize.width, displaySize.height))
            guard let remote = URL(string: normalizeThumbnailURL(urlString, pixels: rung)) else { return nil }
            imageURL = remote
        }
        guard contentMode == .fill else { return ImageRequest(url: imageURL) }
        var processors: [any ImageProcessing] = [.resize(size: displaySize, unit: .pixels, contentMode: .aspectFill)]
        // A video's picture becomes a square cover, without its black bars.
        if imageURL.host() == "i.ytimg.com" {
            processors.insert(ImageProcessors.Anonymous(id: "video-cover") { $0.centerCroppedSquare() }, at: 0)
        }
        return ImageRequest(url: imageURL, processors: processors)
    }

    private func loadImage(_ request: ImageRequest?) async {
        let source = source
        guard let request else {
            loadedImage = nil
            return
        }
        if let cached = Self.cachedImage(for: request) {
            loadedImage = cached
            Self.rememberAnySize(cached, for: source)
            return
        }
        // This task only runs again when the view reappears, so a failure
        // would otherwise leave the cover blank for as long as it stays on screen.
        var retryDelays: [Duration] = [.seconds(1), .seconds(3)]
        while true {
            do {
                let image = try await ImagePipeline.shared.image(for: request)
                guard !Task.isCancelled else { return }
                Self.rememberAnySize(image, for: source)
                withAnimation(.easeInOut(duration: 0.2)) {
                    loadedImage = image
                }
                return
            } catch {
                guard !Task.isCancelled else { return }
                guard !retryDelays.isEmpty else {
                    Log.playlistCover.notice("Artwork failed after retries: \(error)")
                    loadedImage = nil
                    return
                }
                try? await Task.sleep(for: retryDelays.removeFirst())
            }
        }
    }

    private var placeholderView: some View {
        Image(systemName: "music.note")
            .resizable()
            .scaledToFit()
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGray6))
    }
}

// Compiled once: `normalizeThumbnailURL` runs on every image render.
private let thumbnailCropSuffixRegex = try? NSRegularExpression(pattern: "(?<=[sh]\\d+)-c")
private let thumbnailSizeRegex = try? NSRegularExpression(pattern: "w(\\d+)-h(\\d+)")

private func normalizeThumbnailURL(_ urlString: String, pixels: Int) -> String {
    var url = urlString

    if let regex = thumbnailCropSuffixRegex {
        url = regex.stringByReplacingMatches(in: url, range: NSRange(url.startIndex..., in: url), withTemplate: "")
    }

    if url.contains("googleusercontent.com") || url.contains("ggpht.com") {
        if let match = thumbnailSizeRegex,
           let result = match.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
           let wRange = Range(result.range(at: 1), in: url),
           let hRange = Range(result.range(at: 2), in: url),
           let w = Int(url[wRange]),
           let h = Int(url[hRange]) {
            let size = "w\(pixels)-h\(pixels)"
            if size != "w\(w)-h\(h)" {
                url = url.replacingOccurrences(of: "w\(w)-h\(h)", with: size)
            }
        } else if let base = url.split(separator: "=").first {
            // Bare CDN URL with no size params: pin an explicit size instead
            // of trusting the server default.
            url = String(base) + "=w\(pixels)-h\(pixels)"
        }
    }

    return url
}
