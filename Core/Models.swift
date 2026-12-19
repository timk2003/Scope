import Foundation

enum Area: String, CaseIterable, Codable, Identifiable, Sendable, CodingKeyRepresentable {
    case overview = "Übersicht"
    case technology = "Technologien"
    case seo = "SEO & Keywords"
    case company = "Unternehmen"
    case infrastructure = "Infrastruktur"
    case footprint = "Digital Footprint"
    case security = "Security"
    case research = "Deep Research"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .technology: "cpu"
        case .seo: "text.magnifyingglass"
        case .company: "building.2"
        case .infrastructure: "network"
        case .footprint: "link"
        case .security: "shield"
        case .research: "books.vertical"
        }
    }

    static var modules: [Self] { allCases.filter { $0 != .overview } }
}

enum Confidence: String, Codable, Sendable {
    case confirmed = "Bestätigt"
    case probable = "Wahrscheinlich"
    case unavailable = "Nicht verfügbar"
    case conflicting = "Widersprüchlich"
}

struct Source: Codable, Hashable, Sendable {
    let name: String
    let url: URL
    var retrievedAt: Date = .now
}

struct Finding: Codable, Identifiable, Sendable {
    var id = UUID()
    let group: String
    let title: String
    let value: String
    let source: Source?
    var confidence: Confidence = .confirmed
    var detail: String? = nil
    var link: URL? = nil
    var technology: TechnologyDetails? = nil
    var origin: EvidenceOrigin? = nil
}

struct Report: Codable, Identifiable, Sendable {
    var id = UUID()
    let input: URL
    let finalURL: URL
    var createdAt: Date = .now
    let title: String
    let modules: [Area: [Finding]]
    var siteIcon: Data? = nil
    var intelligence: Intelligence? = nil

    var host: String { finalURL.host() ?? finalURL.absoluteString }
    var name: String {
        let names = modules[.company, default: []].filter { $0.title == "Unternehmensname" }
        return names.first(where: { $0.confidence == .confirmed })?.value
            ?? names.first(where: { $0.confidence == .probable })?.value ?? host
    }
    func findings(_ area: Area) -> [Finding] { modules[area, default: []] }
}

enum AnalysisError: LocalizedError {
    case invalidURL, invalidResponse, status(Int), redirects, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalidURL: L10n.text("Gib eine gültige öffentliche HTTP- oder HTTPS-Adresse ein.")
        case .invalidResponse: L10n.text("Die Quelle lieferte keine verwertbare Antwort.")
        case .status(let status): L10n.format("Die Quelle antwortete mit HTTP %@.", String(status))
        case .redirects: L10n.text("Die Weiterleitung wurde außerhalb des vorgesehenen Bereichs beendet.")
        case .tooLarge: L10n.text("Die Antwort überschreitet das Größenlimit.")
        }
    }
}

func webURL(_ input: String) throws -> URL {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    guard var parts = URLComponents(string: raw) else { throw AnalysisError.invalidURL }
    parts.fragment = nil
    guard let url = parts.url, isWebURL(url), let host = url.host(),
          host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost")
    else { throw AnalysisError.invalidURL }
    return url
}

func isWebURL(_ url: URL) -> Bool {
    ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        && url.host() != nil && url.user() == nil && url.password() == nil
}

func origin(_ url: URL) -> URL {
    var parts = URLComponents(url: url, resolvingAgainstBaseURL: true)!
    parts.path = "/"
    parts.query = nil
    parts.fragment = nil
    return parts.url ?? url
}

func sameOrigin(_ first: URL, _ second: URL) -> Bool {
    let firstScheme = first.scheme?.lowercased()
    let secondScheme = second.scheme?.lowercased()
    return firstScheme == secondScheme && first.host()?.lowercased() == second.host()?.lowercased()
        && (first.port ?? (firstScheme == "https" ? 443 : 80)) == (second.port ?? (secondScheme == "https" ? 443 : 80))
}

func capture(_ pattern: String, in text: String, group: Int = 1) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          group < match.numberOfRanges, let range = Range(match.range(at: group), in: text) else { return nil }
    return String(text[range])
}

extension String {
    var cleaned: String {
        replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

func endpoint(_ base: String, _ items: [String: String]) -> URL {
    var components = URLComponents(string: base)!
    components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    return components.url!
}

func unavailable(_ group: String, _ title: String, _ reason: String, source: Source? = nil) -> Finding {
    Finding(group: group, title: title, value: reason, source: source, confidence: .unavailable)
}
