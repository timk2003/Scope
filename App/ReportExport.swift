import CoreGraphics
import CoreText
import Foundation
import UniformTypeIdentifiers

enum ReportExport {
    enum Format: String, Sendable {
        case json, pdf
        var contentType: UTType { self == .json ? .json : .pdf }
    }

    static func write(_ report: Report, format: Format, to url: URL) throws {
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(report).write(to: url, options: .atomic)
        case .pdf:
            try pdf(report).write(to: url, options: .atomic)
        }
    }

    static func pdf(_ report: Report) throws -> Data {
        guard let data = CFDataCreateMutable(nil, 0), let consumer = CGDataConsumer(data: data) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var rect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let metadata = [kCGPDFContextTitle as String: "Scope – \(report.host)", kCGPDFContextCreator as String: "Scope"]
        guard let context = CGContext(consumer: consumer, mediaBox: &rect, metadata as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }

        let ink = CGColor(gray: 0.1, alpha: 1)
        let muted = CGColor(gray: 0.35, alpha: 1)
        let accent = CGColor(red: 0.69, green: 0.09, blue: 0.09, alpha: 1)
        let date = ISO8601DateFormatter()
        var y: CGFloat = 790
        var page = 0

        func text(_ string: String, size: CGFloat, bold: Bool = false, color: CGColor) -> NSAttributedString {
            let family = bold ? "Helvetica-Bold" : "Helvetica"
            let font = CTFontCreateWithName(family as CFString, size, nil)
            return NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ])
        }

        func endPage() {
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: 45, y: 29)
            CTLineDraw(CTLineCreateWithAttributedString(text("Scope  ·  \(report.host)  ·  \(page)", size: 8, color: muted)), context)
            context.endPDFPage()
        }

        func beginPage() {
            if page > 0 { endPage() }
            page += 1
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            y = 790
        }

        func paragraph(_ value: String, size: CGFloat = 10, bold: Bool = false,
                       color: CGColor, gap: CGFloat = 5, link: URL? = nil) {
            guard !value.isEmpty else { return }
            let attributed = text(value, size: size, bold: bold, color: color)
            let setter = CTFramesetterCreateWithAttributedString(attributed)
            let minY: CGFloat = 57
            var offset = 0
            while offset < attributed.length {
                if y - minY < size * 2.4 { beginPage() }
                let remaining = CFRange(location: offset, length: attributed.length - offset)
                let height = ceil(CTFramesetterSuggestFrameSizeWithConstraints(
                    setter, remaining, nil, CGSize(width: 505, height: CGFloat.greatestFiniteMagnitude), nil
                ).height) + 2
                let visibleHeight = min(y - minY, height)
                let box = CGRect(x: 45, y: y - visibleHeight, width: 505, height: visibleHeight)
                let frame = CTFramesetterCreateFrame(setter, remaining, CGPath(rect: box, transform: nil), nil)
                let range = CTFrameGetVisibleStringRange(frame)
                if range.length == 0 { beginPage(); continue }
                context.textMatrix = .identity
                CTFrameDraw(frame, context)
                if let link { context.setURL(link as CFURL, for: box) }
                y -= visibleHeight + gap
                offset += range.length
                if offset < attributed.length { beginPage() }
            }
        }

        beginPage()
        paragraph("Scope", size: 12, bold: true, color: accent)
        paragraph(report.host, size: 25, bold: true, color: ink)
        paragraph(report.title, size: 13, color: muted)
        paragraph(report.finalURL.absoluteString, size: 9, color: accent, link: report.finalURL)
        paragraph(L10n.text("Analyse") + " · " + date.string(from: report.createdAt), size: 9, color: muted, gap: 20)
        let sections = Area.modules.map { ($0.rawValue, report.findings($0)) }
            + (report.intelligence?.groups ?? [])
        for (area, rows) in sections where !rows.isEmpty {
            if y < 145 { beginPage() }
            paragraph(L10n.text(area), size: 16, bold: true, color: ink, gap: 10)
            var seen: Set<String> = []
            for group in rows.map(\.group) where seen.insert(group).inserted {
                if y < 115 { beginPage() }
                paragraph(L10n.finding(group), size: 11, bold: true, color: accent, gap: 7)
                for finding in rows where finding.group == group {
                    if y < 105 { beginPage() }
                    let status = [finding.confidence.rawValue, finding.origin?.rawValue].compactMap { $0 }
                        .map { L10n.text($0) }.joined(separator: " · ")
                    paragraph(finding.displayTitle + " · " + status, size: 10, bold: true, color: ink)
                    paragraph(finding.displayValue, color: ink)
                    if let detail = finding.displayDetail { paragraph(detail, size: 8.5, color: muted) }
                    if let source = finding.source {
                        paragraph("\(L10n.finding(source.name)) · \(date.string(from: source.retrievedAt))\n\(source.url.absoluteString)",
                                  size: 8, color: accent, gap: 9, link: source.url)
                    }
                    if let link = finding.link, link != finding.source?.url {
                        paragraph(link.absoluteString, size: 8, color: accent, gap: 9, link: link)
                    }
                }
            }
        }
        endPage()
        context.closePDF()
        return data as Data
    }
}
