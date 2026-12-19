import Foundation
import ImageIO
import UniformTypeIdentifiers

enum SiteIcon {
    static func fetch(from site: Site, http: HTTP) async -> Data? {
        let home = site.home
        let base = origin(home.http.url)
        let declared = home.all("link").compactMap { element -> (url: URL, rank: Int)? in
            let rel = element["rel"]?.lowercased().split(separator: " ") ?? []
            guard rel.contains("icon") || rel.contains("apple-touch-icon"),
                  let url = element["href"].flatMap(home.resolve), sameOrigin(url, base),
                  !["svg", "svgz"].contains(url.pathExtension.lowercased()) else { return nil }
            let size = element["sizes"].flatMap { capture(#"\b(\d{1,4})x\d{1,4}"#, in: $0) }.flatMap(Int.init) ?? 32
            return (url, min(256, size))
        }.sorted { $0.rank > $1.rank }.map(\.url)
        var seen: Set<URL> = []
        let candidates = (Array(declared.prefix(2)) + [base.appending(path: "favicon.ico")])
            .filter { site.robots.allows($0) && seen.insert($0).inserted }
        for url in candidates.prefix(3) {
            guard !Task.isCancelled else { return nil }
            if let response = try? await http.fetch(url, maxBytes: 512_000, within: base, pathAllowed: site.robots.allows, timeout: 4),
               response.successful, !response.truncated, let icon = thumbnail(response.body) { return icon }
        }
        return nil
    }

    static func thumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier, "org.webmproject.webp", "com.microsoft.ico"].contains(type)
        else { return nil }
        let count = min(CGImageSourceGetCount(source), type == "com.microsoft.ico" ? 16 : 1)
        let candidates = (0..<count).compactMap { index -> (Int, Int)? in
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...2048).contains(width), (1...2048).contains(height) else { return nil }
            return (index, min(width, height))
        }
        guard let best = candidates.max(by: { $0.1 < $1.1 }),
              let image = CGImageSourceCreateThumbnailAtIndex(source, best.0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              let output = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
