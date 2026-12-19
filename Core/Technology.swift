import Foundation

enum TechCategory: String, CaseIterable, Codable, Sendable {
    case analytics = "Analytics"
    case jsFrameworks = "JavaScript Frameworks"
    case jsLibraries = "JavaScript Libraries"
    case webFrameworks = "Web Frameworks"
    case uiFrameworks = "UI Frameworks"
    case cms = "CMS"
    case commerce = "E-Commerce"
    case cdn = "CDN"
    case hosting = "Hosting"
    case server = "Webserver"
    case development = "Development Tools"
    case build = "Build Tools"
    case staticSites = "Static Site Generators"
    case marketing = "Marketing"
    case payments = "Payment Processing"
    case performance = "Performance"
    case security = "Security"
    case fonts = "Fonts"
    case icons = "Icon Libraries"
    case other = "Miscellaneous"
}

struct TechnologyEvidence: Codable, Hashable, Sendable {
    let method: String
    let sample: String
    let source: Source
    var version: String? = nil
}

struct TechnologyDetails: Codable, Sendable {
    let categories: [TechCategory]
    let officialURL: URL?
    let icon: String?
    let score: Int
    let versions: [String]
    let evidence: [TechnologyEvidence]
    let inferred: Bool
}

struct Fingerprint: Decodable, Sendable {
    struct Signal: Decodable, Sendable {
        let field: String
        let regex: String
        var versionGroup: Int?
        var weight: Int?
    }

    struct Implication: Decodable, Sendable {
        let name: String
        let score: Int
    }

    let name: String
    let categories: [TechCategory]
    let website: URL?
    let icon: String?
    let signals: [Signal]
    let minimumScore: Int?
    let minimumFamilies: Int?
    let requires: [String]?
    let implies: [Implication]?
}

struct BrowserTiming: Codable, Sendable {
    let url: String
    let kind: String
    let proto: String?
}

struct BrowserSnapshot: Codable, Sendable {
    let dom: String
    let globals: [String: String]
    let resources: [String]
    let timings: [BrowserTiming]
    let protocolName: String?
    var styles: String? = nil
}

enum BrowserOutcome: Sendable {
    case disabled
    case unavailable(String)
    case observed(BrowserSnapshot, Source)
}

enum TechnologyAnalyzer {
    private struct Input {
        let field: String
        let value: String
        let source: Source
        let length: Int
    }

    private struct Hit {
        let evidence: TechnologyEvidence
        let family: String
        let weight: Int
    }

    private struct Detection {
        let rule: Fingerprint
        let evidence: [TechnologyEvidence]
        let score: Int
        let inferred: Bool
    }

    static func sampleAssets(from site: Site, http: HTTP) async -> [HTTPPage] {
        let assets = await sample(assetURLs(for: site), site: site, http: http)
        return assets + (await sampleLicenseNotices(in: assets, site: site, http: http))
    }

    static func assetURLs(for site: Site) -> [URL] {
        let home = site.home
        let robots = site.robots
        let base = origin(home.http.url)
        let styles = home.all("link").filter { $0["rel"]?.lowercased().split(separator: " ").contains("stylesheet") == true }
            .compactMap { $0["href"].flatMap(home.resolve) }
        let scripts = home.all("script").compactMap { $0["src"].flatMap(home.resolve) }
        let preloads = home.all("link").filter { ["script", "worker"].contains($0["as"]?.lowercased() ?? "") || $0["rel"] == "modulepreload" }
            .compactMap { $0["href"].flatMap(home.resolve) }
        func eligible(_ url: URL) -> Bool { sameOrigin(url, base) && robots.allows(url) }
        func scriptPriority(_ url: URL) -> Int {
            let name = url.lastPathComponent.lowercased()
            if name.contains("turbopack") || name.contains("webpack") { return 7 }
            if name.hasPrefix("main-app") || name.hasPrefix("main.") || name.contains("framework") { return 6 }
            if name.contains("runtime") || name.contains("app-index") { return 5 }
            if name.contains("polyfill") { return 0 }
            return 2
        }
        let eligibleScripts = (scripts + preloads).filter(eligible)
        let ordered = eligibleScripts.enumerated().sorted {
            let a = scriptPriority($0.element)
            let b = scriptPriority($1.element)
            return a == b ? $0.offset < $1.offset : a > b
        }.map(\.element)
        var seen: Set<URL> = []
        // Linked WordPress theme stylesheets can expose their public theme header.
        let primaryTheme = styles.filter { $0.path().contains("/wp-content/themes/") && $0.lastPathComponent == "style.css" }
        let css = (primaryTheme + styles).filter { eligible($0) && seen.insert($0).inserted }.prefix(3)
        let js = ordered.filter { seen.insert($0).inserted }.prefix(8)
        return Array(css) + Array(js)
    }

    static func sampleDynamicAssets(_ snapshot: BrowserSnapshot, excluding assets: [HTTPPage],
                                    site: Site, http: HTTP) async -> [HTTPPage] {
        let base = origin(site.home.http.url)
        var seen = Set(assets.map(\.url))
        let urls = snapshot.timings.filter { ["script", "link", "css"].contains($0.kind) }
            .compactMap { item -> URL? in
                guard let url = URL(string: item.url), sameOrigin(url, base), site.robots.allows(url),
                      ["js", "mjs", "css"].contains(url.pathExtension.lowercased()), seen.insert(url).inserted else { return nil }
                return url
            }
        return await sample(Array(urls.prefix(3)), site: site, http: http)
    }

    private static func sample(_ urls: [URL], site: Site, http: HTTP) async -> [HTTPPage] {
        let base = origin(site.home.http.url)
        let robots = site.robots
        return await withTaskGroup(of: (Int, HTTPPage?).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask {
                    let result = try? await http.fetch(url, maxBytes: 570_000, within: base, pathAllowed: { robots.allows($0) }, timeout: 5)
                    guard let result, result.successful else { return (index, nil) }
                    let type = result.headers["content-type"]?.lowercased() ?? ""
                    guard !type.contains("html"), type.contains("css") || type.contains("javascript")
                        || ["css", "js", "mjs"].contains(result.url.pathExtension.lowercased()) else { return (index, nil) }
                    return (index, result)
                }
            }
            var output: [(Int, HTTPPage?)] = []
            for await entry in group { output.append(entry) }
            return output.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    private static func sampleLicenseNotices(in scripts: [HTTPPage], site: Site, http: HTTP) async -> [HTTPPage] {
        let base = origin(site.home.http.url)
        let robots = site.robots
        var seen: Set<URL> = []
        let urls = scripts.compactMap { script -> URL? in
            guard ["js", "mjs"].contains(script.url.pathExtension.lowercased()),
                  let file = capture(#"For license information please see ([a-z0-9._-]{3,140}\.LICENSE\.txt)\b"#,
                                     in: String(script.text.prefix(3000))),
                  let url = URL(string: file, relativeTo: script.url)?.absoluteURL,
                  sameOrigin(url, base), robots.allows(url), seen.insert(url).inserted else { return nil }
            return url
        }
        var result: [HTTPPage] = []
        for url in urls.prefix(2) {
            if let file = try? await http.fetch(url, maxBytes: 65_000, within: base, pathAllowed: { robots.allows($0) }, timeout: 4),
               file.successful, file.headers["content-type"]?.lowercased().contains("text/plain") == true {
                result.append(file)
            }
        }
        return result
    }

    static func analyze(_ pages: [HTMLPage], fingerprints: [Fingerprint], assets: [HTTPPage] = [],
                        dns: [Finding] = [], browser: BrowserOutcome = .disabled) -> [Finding] {
        let inputs = observations(pages: pages, assets: assets, dns: dns, browser: browser)
        let byField = Dictionary(grouping: inputs, by: \.field)
        var direct: [String: Detection] = [:]
        let rules = Dictionary(fingerprints.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for rule in fingerprints {
            // Correlated matches (e.g. the same URL on five pages) count once.
            var hits: [Hit] = []
            var seen: Set<TechnologyEvidence> = []
            for signal in rule.signals {
                guard let values = byField[signal.field], !values.isEmpty,
                      let regex = try? NSRegularExpression(pattern: signal.regex, options: [.caseInsensitive]) else { continue }
                let matchConfidence = min(100, max(0, signal.weight ?? 75))
                var matchKeys: Set<String> = []
                for input in values {
                    let range = NSRange(location: 0, length: input.length)
                    var counter = 0
                    regex.enumerateMatches(in: input.value, range: range) { result, _, stop in
                        guard let result, let match = Range(result.range, in: input.value) else { return }
                        counter += 1
                        if counter >= 5 { stop.pointee = true }
                        let version = observedVersion(input.value, result: result, signal: signal, weight: matchConfidence)
                        let snippet = evidenceSnippet(String(input.value[match].prefix(125)))
                        guard !snippet.isEmpty else { return }
                        let family = evidenceFamily(signal.field)
                        let key = family + "\0" + snippet.lowercased() + "\0" + (version ?? "")
                        guard matchKeys.insert(key).inserted else { return }
                        let method = input.source.name == "Bundle-Lizenzhinweis" && signal.field == "javascript"
                            ? input.source.name : methodName(signal.field)
                        let evidence = TechnologyEvidence(method: method, sample: snippet, source: input.source, version: version)
                        if seen.insert(evidence).inserted { hits.append(Hit(evidence: evidence, family: family, weight: matchConfidence)) }
                    }
                }
            }
            let weights = Dictionary(grouping: hits, by: \.family).values.compactMap { $0.map(\.weight).max() }
            let score = strength(weights)
            guard !hits.isEmpty, score >= (rule.minimumScore ?? 72), weights.count >= (rule.minimumFamilies ?? 1) else { continue }
            let ranked = hits.sorted {
                if ($0.evidence.version != nil) != ($1.evidence.version != nil) { return $0.evidence.version != nil }
                return $0.weight > $1.weight
            }
            // Keep each independently observed version even if other evidence is plentiful.
            var output: [TechnologyEvidence] = []
            var versions: Set<String> = []
            for hit in ranked where output.count < 14 {
                if let version = hit.evidence.version, versions.insert(version).inserted { output.append(hit.evidence) }
            }
            output += ranked.map(\.evidence).filter { !output.contains($0) }.prefix(max(0, 14 - output.count))
            direct[rule.name] = Detection(rule: rule, evidence: output, score: score, inferred: false)
        }

        // Resolve prerequisites and explicit implications to a fixed point, never by absence.
        var detections: [String: Detection] = [:]
        for _ in 0..<rules.count {
            let count = detections.count
            for item in direct.values.sorted(by: { $0.rule.name < $1.rule.name })
            where (item.rule.requires ?? []).allSatisfy({ detections[$0] != nil }) {
                detections[item.rule.name] = item
            }
            let observations = Array(detections.values.filter { !$0.inferred }).sorted { $0.score > $1.score }
            for item in observations {
                guard let source = item.evidence.first?.source else { continue }
                for implication in item.rule.implies ?? [] {
                    guard direct[implication.name] == nil, let target = rules[implication.name],
                          (target.requires ?? []).allSatisfy({ detections[$0] != nil }) else { continue }
                    let score = min(89, implication.score, item.score)
                    if let previous = detections[implication.name], previous.score >= score { continue }
                    let evidence = TechnologyEvidence(method: "Abgeleitete Erkennung", sample: "Abhängigkeit von \(item.rule.name)", source: source)
                    detections[implication.name] = Detection(rule: target, evidence: [evidence], score: score, inferred: true)
                }
            }
            if count == detections.count { break }
        }

        var rows: [Finding] = detections.values.map { detection in
            let rule = detection.rule
            let versions = Set(detection.evidence.compactMap(\.version)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            let protocols = detection.evidence.filter { $0.method == "Ausgehandeltes Protokoll" }
            let value: String
            if rule.name == "HTTP/3" {
                value = protocols.isEmpty ? "Angekündigt über Alt-Svc" : "Tatsächlich ausgehandelt"
            } else if versions.isEmpty {
                value = detection.inferred ? "Abgeleitet" : "Erkannt"
            } else { value = versions.joined(separator: " / ") }
            let evidenceText = detection.evidence.map {
                "\($0.method)\($0.version.map { " · Version " + $0 } ?? "") · \($0.sample)\n\($0.source.url.absoluteString)"
            }.joined(separator: "\n\n")
            return Finding(group: rule.categories.first?.rawValue ?? TechCategory.other.rawValue, title: rule.name,
                           value: "\(value) · \(detection.score)/100", source: detection.evidence.first?.source,
                           confidence: versions.count > 1 ? .conflicting : (rule.name == "HTTP/3" && !protocols.isEmpty ? .confirmed : .probable),
                           detail: evidenceText, link: rule.website,
                           technology: TechnologyDetails(categories: rule.categories, officialURL: rule.website, icon: rule.icon,
                                                         score: detection.score, versions: versions, evidence: detection.evidence, inferred: detection.inferred))
        }.sorted { ($0.group, $0.title) < ($1.group, $1.title) }
        if rows.isEmpty {
            rows.append(unavailable("Fingerprinting", "Technologien", "In der Stichprobe wurden keine passenden Signale gefunden.", source: pages.first?.source))
        }
        if case .unavailable(let reason) = browser {
            rows.append(unavailable("Laufzeitanalyse", "WebKit", reason, source: pages.first?.source))
        }
        return rows
    }

    private static func observations(pages: [HTMLPage], assets: [HTTPPage], dns: [Finding], browser: BrowserOutcome) -> [Input] {
        var result: [Input] = []
        func add(_ field: String, _ value: String?, _ source: Source) {
            guard let value, !value.isEmpty else { return }
            result.append(Input(field: field, value: value, source: source, length: value.utf16.count))
        }
        func resource(_ raw: String, source: Source, network: Bool = false) {
            guard let url = URL(string: raw, relativeTo: source.url)?.absoluteURL, let url = publicEvidenceURL(url) else { return }
            let reference = Source(name: network ? "WebKit-Netzwerkressource" : "Deklarierte Ressource", url: url, retrievedAt: source.retrievedAt)
            add(network ? "network" : "resource", url.absoluteString, reference)
            if let filename = url.path().split(separator: "/").last, !network {
                add("assetFilename", String(filename), reference)
            }
        }
        for page in pages {
            let source = page.source
            add("html", String(page.http.text.prefix(750_000)), source)
            add("generator", page.meta("generator"), source)
            add("cookie", page.http.cookieAttributes().map(\.name).joined(separator: "\n"), page.http.source)
            add("style", page.all("style").map(\.text).joined(separator: "\n"), source)
            add("javascript", page.all("script").filter { ($0["type"] ?? "").lowercased() != "application/ld+json" }
                .map(\.text).joined(separator: "\n"), source)
            add("meta", page.all("meta").compactMap {
                guard let label = $0["name"] ?? $0["property"], let value = $0["content"] else { return nil }
                return label + "=" + value
            }.joined(separator: "\n"), source)
            for value in page.resources { resource(value, source: source) }
            for image in page.all("img").prefix(50) {
                if let url = image["src"] { resource(url, source: source) }
            }
            for (key, value) in page.http.headers where key != "set-cookie" {
                add("header:" + key, value, page.http.source)
            }
            add("protocol", page.http.transport?.components(separatedBy: " · ").first, page.http.source)
        }
        for asset in assets {
            let css = asset.headers["content-type"]?.contains("text/css") == true || asset.url.pathExtension.lowercased() == "css"
            let notice = asset.url.lastPathComponent.lowercased().hasSuffix(".license.txt")
            let source = Source(name: css ? "Verlinktes Stylesheet" : (notice ? "Bundle-Lizenzhinweis" : "Verlinktes Skript"),
                                url: publicEvidenceURL(asset.url) ?? asset.url, retrievedAt: asset.date)
            add(css ? "stylesheet" : "javascript", asset.text, source)
            resource(source.url.absoluteString, source: source)
        }
        for entry in dns where entry.group == "DNS" && entry.confidence == .confirmed {
            if let source = entry.source { add("dns:" + entry.title.lowercased(), entry.value, source) }
        }
        if case let .observed(snapshot, source) = browser {
            add("dom", snapshot.dom, source)
            add("stylesheet", snapshot.styles, source)
            for (path, value) in snapshot.globals { add("global:" + path, value, source) }
            for raw in snapshot.resources { resource(raw, source: source) }
            for item in snapshot.timings { resource(item.url, source: source, network: true) }
            // A subresource's protocol is not evidence that the site navigation used it.
            add("protocol", snapshot.protocolName, source)
        }
        return result
    }

    private static let versionPattern = try! NSRegularExpression(
        pattern: #"^[0-9]{1,6}(?:\.[0-9]{1,6}){1,3}(?:(?:-[0-9A-Za-z][0-9A-Za-z.-]*)|(?:[ab][0-9]+))?(?:\+[0-9A-Za-z][0-9A-Za-z.-]*)?$"#
    )

    private static func observedVersion(_ text: String, result: NSTextCheckingResult, signal: Fingerprint.Signal, weight: Int) -> String? {
        guard weight >= 77, let group = signal.versionGroup, group > 0, group < result.numberOfRanges,
              let range = Range(result.range(at: group), in: text) else { return nil }
        let candidate = String(text[range])
        guard candidate.count <= 90, versionPattern.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil else { return nil }
        return candidate
    }

    private static func strength(_ weights: [Int]) -> Int {
        guard let strongest = weights.max() else { return 0 }
        // Independent channel corroboration raises the strongest signal by at most 18 points.
        let corroboration = weights.reduce(0, +) - strongest
        return min(100, strongest + min(18, corroboration / 4))
    }

    private static func evidenceFamily(_ field: String) -> String {
        switch field {
        case "dom", "html", "generator", "meta": "Dokument"
        case "style", "stylesheet": "CSS"
        case "resource", "network", "assetFilename": "URL"
        case let field where field.hasPrefix("global:"): "JavaScript-Laufzeit"
        case let field where field.hasPrefix("header:"): "HTTP-Header"
        case let field where field.hasPrefix("dns:"): "DNS"
        default: field
        }
    }

    private static func methodName(_ field: String) -> String {
        if field.hasPrefix("header:") { return "HTTP-Header " + field.dropFirst(7) }
        if field.hasPrefix("global:") { return "JavaScript-Global " + field.dropFirst(7) }
        if field.hasPrefix("dns:") { return "DNS " + field.dropFirst(4).uppercased() }
        return ["html": "HTML-Muster", "dom": "Gerenderter DOM", "resource": "Ressourcen-URL",
                "network": "Geladene Ressource", "assetFilename": "Dateiname", "generator": "Generator-Meta-Tag",
                "cookie": "Cookie-Name", "style": "Inline-CSS", "stylesheet": "Stylesheet",
                "javascript": "JavaScript-Bundle", "meta": "Meta-Tag", "protocol": "Ausgehandeltes Protokoll"][field] ?? field
    }

    static func publicEvidenceURL(_ url: URL) -> URL? {
        guard isWebURL(url), var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.fragment = nil
        let kept = (parts.queryItems ?? []).filter {
            ["v", "ver", "version", "family"].contains($0.name.lowercased())
                && ($0.value?.count ?? 0) <= 120
        }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url
    }

    private static func evidenceSnippet(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"(?i)\b(?:token|secret|api[_-]?key|session|signature)\s*=\s*[^&"' ]+"#,
                                 with: "[entfernt]", options: .regularExpression).cleaned
    }
}
