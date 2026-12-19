import Foundation
import NaturalLanguage

struct Site: Sendable {
    let home: HTMLPage
    var pages: [HTMLPage]
    var crawlFindings: [Finding]
    let robots: Robots

    static func start(_ entry: URL, http: HTTP) async throws -> Site {
        // The user explicitly requested this URL. Subsequent discovery honors robots.txt.
        let response = try await http.fetch(entry)
        guard response.successful else { throw AnalysisError.status(response.status) }
        let home = HTMLPage(response)
        let base = origin(response.url)
        let robotsURL = base.appending(path: "robots.txt")
        let page = try? await http.fetch(robotsURL, maxBytes: 150_000, within: base)
        var policy = Robots(page?.successful == true ? page?.text ?? "" : "")
        // For communication/5xx failures and explicit access restrictions, skip discovery.
        let status = page?.status
        policy.blocked = status == nil || status == 401 || status == 403 || status == 429 || (status ?? 0) >= 500
        let robotsSource = page?.source ?? Source(name: "robots.txt", url: robotsURL)
        let row: Finding
        if let page, page.successful {
            row = Finding(group: "Crawl", title: "robots.txt",
                          value: "\(policy.rules.count) relevante Regeln · \(policy.sitemaps.count) Sitemap-Verweise",
                          source: robotsSource, detail: String(page.text.prefix(7500)))
        } else {
            row = unavailable("Crawl", "robots.txt", status.map { "HTTP \($0)" } ?? "Abruf fehlgeschlagen", source: robotsSource)
        }
        return Site(home: home, pages: [home], crawlFindings: [row], robots: policy)
    }

    mutating func discover(using http: HTTP) async {
        let home = self.home
        let robots = self.robots
        let base = origin(home.http.url)
        let sitemapURL = robots.sitemaps.compactMap(home.resolve)
            .first { sameOrigin($0, base) } ?? base.appending(path: "sitemap.xml")
        var sitemapLinks: [URL] = []
        if robots.allows(sitemapURL) {
            do {
                let response = try await http.fetch(sitemapURL, maxBytes: 700_000, within: base, pathAllowed: robots.allows)
                guard response.successful else { throw AnalysisError.status(response.status) }
                guard let sitemap = Sitemap(response.body) else {
                    throw response.truncated ? AnalysisError.tooLarge : AnalysisError.invalidResponse
                }
                sitemapLinks = sitemap.locations.compactMap(home.resolve)
                let label = sitemap.index ? "Sitemap-Index" : "Sitemap"
                crawlFindings.append(Finding(group: "Crawl", title: label, value: "\(sitemapLinks.count) Einträge",
                                             source: response.source))
                if sitemap.index,
                   let child = sitemapLinks.first(where: { sameOrigin($0, base) && robots.allows($0) }),
                   let childPage = try? await http.fetch(child, maxBytes: 700_000, within: base, pathAllowed: robots.allows),
                   childPage.successful, let parsed = Sitemap(childPage.body), !parsed.index {
                    sitemapLinks = parsed.locations.compactMap(home.resolve)
                    crawlFindings.append(Finding(group: "Crawl", title: "Unter-Sitemap",
                                                 value: "\(sitemapLinks.count) Einträge", source: childPage.source))
                } else if sitemap.index { sitemapLinks = [] }
            } catch {
                crawlFindings.append(unavailable("Crawl", "Sitemap", error.localizedDescription,
                                                 source: Source(name: "Sitemap", url: sitemapURL)))
            }
        } else {
            crawlFindings.append(unavailable("Crawl", "Sitemap", "Der weitere Abruf ist durch robots.txt begrenzt.",
                                             source: Source(name: "Sitemap", url: sitemapURL)))
        }
        let primaryLanguage = routeLanguage(home.http.url) ?? home.first("html")?["lang"].map { String($0.prefix(2)).lowercased() }
        let alternate = home.all("link").compactMap { element -> URL? in
            let language = String((element["hreflang"] ?? "").lowercased().prefix(2))
            guard element["rel"]?.lowercased() == "alternate", ["de", "en"].contains(language),
                  language != primaryLanguage, let url = element["href"].flatMap(home.resolve), url != home.http.url else { return nil }
            return url
        }
        var seen: Set<URL> = [home.http.url, base]
        let candidates = (home.links + alternate.map { SiteLink(url: $0, label: "") }
                          + sitemapLinks.map { SiteLink(url: $0, label: "") })
            .filter { sameOrigin($0.url, base) && robots.allows($0.url) && $0.url.query() == nil
                && isContent($0.url) && seen.insert($0.url).inserted }
        var scored: [(index: Int, link: SiteLink, score: Int)] = []
        for (index, link) in candidates.enumerated() {
            let paths = link.url.path().split(separator: "/")
            let language = routeLanguage(link.url)
            let bonus = language == primaryLanguage ? 3 : 0
            let depthPenalty = paths.count > (language == nil ? 1 : 2) ? 2 : 0
            scored.append((index, link, priority(link) * 10 + bonus - depthPenalty))
        }
        let sorted: [SiteLink] = scored.sorted {
            $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score
        }.map(\.link)
        let roles: [PageRole] = [.imprint, .about, .contact, .pricing, .partners, .press, .products, .privacy]
        var priorityPages = roles.compactMap { role in sorted.first { pageRole($0.url) == role } }
        if let translated = alternate.first, let match = sorted.first(where: { $0.url == translated }) {
            priorityPages.append(match)
        }
        var orderedURLs: Set<URL> = []
        let ordered = (priorityPages + sorted).filter { orderedURLs.insert($0.url).inserted }
        let results = await withTaskGroup(of: (Int, HTTPPage?, String?).self) { group in
            for (index, link) in ordered.prefix(10).enumerated() {
                group.addTask {
                    do {
                        return (index, try await http.fetch(link.url, maxBytes: 525_000, within: base,
                                                           pathAllowed: robots.allows), nil)
                    } catch { return (index, nil, error.localizedDescription) }
                }
            }
            var entries: [(Int, HTTPPage?, String?)] = []
            for await entry in group { entries.append(entry) }
            return entries.sorted { $0.0 < $1.0 }
        }
        var finalURLs: Set<URL> = [home.http.url]
        for (index, response, error) in results {
            let url = ordered[index].url
            let source = Source(name: "Interner Link", url: url, retrievedAt: response?.date ?? .now)
            if let response {
                if response.successful, response.headers["content-type"]?.lowercased().contains("html") == true,
                   finalURLs.insert(response.url).inserted {
                    pages.append(HTMLPage(response))
                }
                if !response.successful {
                    let isBroken = [404, 410].contains(response.status)
                    crawlFindings.append(Finding(group: "Linkprüfung", title: isBroken ? "Defekter Link" : "Linkstatus",
                                                 value: "HTTP \(response.status) · \(url.path())", source: source,
                                                 confidence: isBroken ? .confirmed : .unavailable))
                }
            } else if let error {
                crawlFindings.append(unavailable("Linkprüfung", url.path(), error, source: source))
            }
        }
        crawlFindings.append(Finding(group: "Crawl", title: "Stichprobe",
                                     value: "\(pages.count) HTML-Seiten · \(results.count) geprüfte interne URLs",
                                     source: home.source, detail: "Externe Links werden erfasst. Ihr HTTP-Status wird nicht abgefragt."))
    }
}

func isContent(_ url: URL) -> Bool {
    let path = url.path().lowercased()
    if ["/logout", "/login", "/checkout", "/cart", "/wp-admin", "/admin", "/signout", "/account", "/api/"]
        .contains(where: { path.contains($0) }) { return false }
    return ["", "html", "htm", "php", "aspx"].contains(url.pathExtension.lowercased())
}

enum PageRole: Equatable {
    case imprint, privacy, terms, about, partners, press, contact, pricing, products, blog, other
    var legal: Bool { self == .imprint || self == .privacy || self == .terms }
}

func routeLanguage(_ url: URL) -> String? {
    guard let first = url.path().split(separator: "/").first?.lowercased(), ["de", "en"].contains(first) else { return nil }
    return first
}

func pageRole(_ url: URL) -> PageRole {
    let parts = url.path().lowercased().split(separator: "/").map(String.init)
    let route = (routeLanguage(url) == nil ? parts.first : parts.dropFirst().first) ?? ""
    let slug = route.replacingOccurrences(of: #"\.(?:html?|php|aspx)$"#, with: "", options: .regularExpression)
    switch slug {
    case "impressum", "imprint", "legal-notice", "legal-notices", "legal_notice", "legalnotices", "mentions-legales": return .imprint
    case "datenschutz", "datenschutzerklaerung", "datenschutzerklärung", "privacy", "privacy-policy", "privacy-notice", "cookie-policy": return .privacy
    case "agb", "terms", "terms-of-service", "terms-and-conditions", "widerruf", "legal": return .terms
    case "ueber-uns", "über-uns", "about", "about-us", "unternehmen", "company", "team", "our-story", "geschichte": return .about
    case "partner", "partners", "partnerschaften", "partnerships", "kooperationen", "our-partners": return .partners
    case "presse", "press", "newsroom", "media", "press-room": return .press
    case "kontakt", "contact", "contact-us", "get-in-touch": return .contact
    case "preise", "pricing", "plans", "tarife", "price", "subscription", "subscriptions": return .pricing
    case "produkte", "products", "product", "features", "funktionen", "services", "leistungen", "collections", "solutions": return .products
    case "blog", "magazin", "insights": return .blog
    default: return .other
    }
}

func priority(_ link: SiteLink) -> Int {
    switch pageRole(link.url) {
    case .imprint: return 8
    case .about: return 7
    case .partners: return 6
    case .press: return 5
    case .privacy: return 4
    case .contact: return 3
    case .pricing: return 7
    case .products: return 3
    case .blog, .terms: return 1
    case .other:
        let input = "\(link.url.path()) \(link.label)".lowercased()
        if ["produkt", "product", "service", "leistung", "news", "investor", "geschichte"].contains(where: input.contains) { return 2 }
        return 0
    }
}

enum SEOAnalyzer {
    static func analyze(_ site: Site) -> [Finding] {
        var findings = site.crawlFindings
        for page in site.pages {
            let group = "Seite · " + page.http.url.path()
            func add(_ title: String, _ value: String?, detail: String? = nil, link: URL? = nil) {
                guard let value, !value.cleaned.isEmpty else { return }
                findings.append(Finding(group: group, title: title, value: value, source: page.source,
                                        detail: detail, link: link))
            }
            func issue(_ title: String, _ value: String, confidence: Confidence = .confirmed) {
                findings.append(Finding(group: "SEO-Hinweise", title: title, value: value,
                                        source: page.source, confidence: confidence))
            }
            add("Seitentitel", page.title)
            let description = page.meta("description")
            add("Meta-Description", description)
            if page.title.isEmpty { issue("Seitentitel fehlt", page.http.url.path()) }
            if description?.cleaned.isEmpty != false { issue("Meta-Description fehlt", page.http.url.path()) }
            let links = page.all("link")
            let canonical = links.first { $0["rel"]?.lowercased().split(separator: " ").contains("canonical") == true }?["href"]
            add("Canonical", canonical.flatMap(page.resolve)?.absoluteString ?? canonical, link: canonical.flatMap(page.resolve))
            if canonical == nil { issue("Canonical nicht angegeben", page.http.url.path(), confidence: .probable) }
            let headings = page.elements.filter { ["h1", "h2", "h3", "h4", "h5", "h6"].contains($0.tag) }
            let h1 = headings.filter { $0.tag == "h1" }
            add("Überschriften", "\(headings.count) · \(h1.count) H1",
                detail: headings.prefix(100).map { "\($0.tag.uppercased())  \($0.text)" }.joined(separator: "\n"))
            if h1.isEmpty { issue("H1 fehlt", page.http.url.path()) }
            if h1.count > 1 { issue("Mehrere H1", "\(h1.count) auf \(page.http.url.path())", confidence: .probable) }
            let openGraph = page.all("meta").compactMap { element -> String? in
                guard let key = element["property"] ?? element["name"], key.lowercased().hasPrefix("og:"),
                      let value = element["content"] else { return nil }
                return "\(key)  \(value)"
            }
            if !openGraph.isEmpty { add("Open Graph", "\(openGraph.count) Eigenschaften", detail: openGraph.joined(separator: "\n")) }
            let schema = Set(page.jsonLD.flatMap { object in
                (object["@type"] as? [String]) ?? (object["@type"] as? String).map { [$0] } ?? []
            }).sorted()
            let scripts = page.all("script").filter { $0["type"]?.lowercased() == "application/ld+json" }
            if !scripts.isEmpty {
                add("JSON-LD", schema.isEmpty ? "\(scripts.count) Skripte vorhanden" : schema.joined(separator: ", "),
                    detail: String(scripts.map(\.text).joined(separator: "\n\n").prefix(12_000)))
            }
            let languages = links.filter { $0["hreflang"] != nil }.compactMap { element -> String? in
                guard let language = element["hreflang"], let target = element["href"] else { return nil }
                return "\(language)  \(target)"
            }
            if !languages.isEmpty { add("Hreflang", "\(languages.count) Angaben", detail: languages.joined(separator: "\n")) }
            let images = page.all("img")
            let missing = images.filter { $0["alt"] == nil }
            let empty = images.filter { $0["alt"]?.cleaned.isEmpty == true }
            add("Bild-Alt-Texte", "\(images.count) Bilder · \(missing.count) ohne Attribut · \(empty.count) leer",
                detail: images.prefix(80).map { "\($0["src"] ?? "Bild")  ·  \($0["alt"] ?? "Alt-Attribut fehlt")" }.joined(separator: "\n"))
            if !missing.isEmpty { issue("Alt-Attribute fehlen", "\(missing.count) Bilder auf \(page.http.url.path())") }
            let host = page.http.url.host()
            let all = Array(Set(page.links.map(\.url))).sorted { $0.absoluteString < $1.absoluteString }
            for (title, items) in [("Interne Links", all.filter { $0.host() == host }),
                                   ("Externe Links", all.filter { $0.host() != host })] {
                add(title, "\(items.count)", detail: items.prefix(100).map(\.absoluteString).joined(separator: "\n"))
            }
            add("Antwortzeit", "\(Int(page.http.seconds * 1000)) ms", detail: "HTTP-Abruf der HTML-Datei inklusive Weiterleitungen. Keine Browser-Messung.")
            add("HTML-Größe", "\(page.http.body.count.formatted()) Bytes" + (page.http.truncated ? " · begrenzt" : ""),
                detail: "Erfasste, dekomprimierte HTTP-Nutzlast.")
            add("Textumfang", "\(page.visibleText.split(whereSeparator: \.isWhitespace).count.formatted()) Wörter")
            add("Status", "HTTP \(page.http.status)")
            if !page.http.redirects.isEmpty {
                add("Weiterleitungen", "\(page.http.redirects.count)", detail: page.http.redirects.map(\.absoluteString).joined(separator: "\n"))
            }
            for (label, directives) in [("Meta robots", page.meta("robots")), ("Meta googlebot", page.meta("googlebot")),
                                        ("X-Robots-Tag", page.http.headers["x-robots-tag"])] {
                let indexingExcluded = directives?.range(of: #"(?i)\b(?:noindex|none)\b"#, options: .regularExpression) != nil
                let legal = pageRole(page.http.url).legal
                add(label, directives, detail: legal && indexingExcluded ? "Indexierung für eine Rechtsseite deaktiviert. Kann beabsichtigt sein." : nil)
                if indexingExcluded && !legal { issue("Noindex auf Inhaltsseite", label, confidence: .probable) }
            }
        }
        let duplicateTitles = Dictionary(grouping: site.pages.filter { !$0.title.isEmpty }, by: \.title)
        for (title, pages) in duplicateTitles.sorted(by: { $0.key < $1.key }) where pages.count > 1 {
            findings.append(Finding(group: "SEO-Hinweise", title: "Mehrfach verwendeter Seitentitel", value: title,
                                    source: pages.first?.source, confidence: .probable,
                                    detail: pages.map { $0.http.url.absoluteString }.joined(separator: "\n")))
        }
        return findings + keywords(site.pages)
    }

    private struct Term {
        var count = 0
        var sources: Set<URL> = []
        let firstSource: Source
    }

    static func keywords(_ pages: [HTMLPage]) -> [Finding] {
        struct LanguageTerms {
            var words: [String: Term] = [:]
            var pairs: [String: Term] = [:]
            var themes: [String: Term] = [:]
        }
        let pages = pages.filter { !pageRole($0.http.url).legal }
        let occurrences = pages.flatMap { page in Set(page.contentBlocks.map { $0.text.lowercased() }) }
            .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        var terms: [String: LanguageTerms] = [:]
        func record(_ term: String, source: Source, in dictionary: inout [String: Term]) {
            dictionary[term, default: Term(firstSource: source)].count += 1
            dictionary[term]?.sources.insert(source.url)
        }
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass, .nameType])
        for page in pages {
            var seen: Set<String> = []
            let languageHint = routeLanguage(page.http.url)
                ?? page.first("html")?["lang"].map { String($0.prefix(2)).lowercased() }
            let fallback = languageHint ?? NLLanguageRecognizer.dominantLanguage(
                for: String(page.contentBlocks.map(\.text).joined(separator: " ").prefix(1600))
            )?.rawValue
            var remaining = 30_000
            for block in page.contentBlocks.prefix(250) where remaining > 0 {
                let input = String(block.text.prefix(min(remaining, 1600)))
                remaining -= input.count
                let normalized = input.lowercased()
                guard (5...1600).contains(input.count), seen.insert(normalized).inserted,
                      occurrences[normalized, default: 0] < 3 || input.count > 180,
                      boilerplate.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)) == nil,
                      let language = block.language.map({ String($0.prefix(2)).lowercased() }) ?? fallback,
                      ["de", "en"].contains(language) else { continue }
                if terms[language] == nil { terms[language] = LanguageTerms() }
                var perLanguage = terms[language, default: LanguageTerms()]
                tagger.string = input
                let range = input.startIndex..<input.endIndex
                tagger.setLanguage(language == "de" ? .german : .english, range: range)
                var people: [Range<String.Index>] = []
                if input.range(of: #"\b\p{Lu}\p{Ll}+\s+\p{Lu}\p{Ll}+\b"#, options: .regularExpression) != nil {
                    tagger.enumerateTags(in: range, unit: .word, scheme: .nameType, options: [.joinNames, .omitWhitespace]) { tag, nameRange in
                        if tag == .personalName { people.append(nameRange) }
                        return true
                    }
                }
                var previous: (value: String, end: String.Index, tag: NLTag?)?
                tagger.enumerateTags(in: range, unit: .word, scheme: .lexicalClass,
                                     options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, wordRange in
                    let original = String(input[wordRange]).lowercased()
                    guard original.count >= 3, original.contains(where: \.isLetter), !stop.contains(original),
                          !people.contains(where: { $0.overlaps(wordRange) }),
                          tag == .noun || tag == .adjective || tag == .otherWord || tag == nil else {
                        previous = nil
                        return true
                    }
                    let lemma = tagger.tag(at: wordRange.lowerBound, unit: .word, scheme: .lemma).0?.rawValue.lowercased() ?? original
                    guard !stop.contains(lemma) else { previous = nil; return true }
                    if tag != .adjective { record(lemma, source: page.source, in: &perLanguage.words) }
                    if let previous, !wordRange.isEmpty, previous.tag != nil || tag != nil,
                       previous.value != original, tag != .adjective,
                       input[previous.end..<wordRange.lowerBound].allSatisfy(\.isWhitespace) {
                        record(previous.value + " " + original, source: page.source, in: &perLanguage.pairs)
                    }
                    previous = (original, wordRange.upperBound, tag)
                    return true
                }
                if ["h1", "h2", "h3"].contains(block.tag), (5...110).contains(input.count),
                   people.isEmpty, normalized.split(separator: " ").count > 1 {
                    record(input, source: page.source, in: &perLanguage.themes)
                }
                terms[language] = perLanguage
            }
        }
        func rows(_ collection: [String: Term], group: String, limit: Int,
                  minimum: Int, detail: String) -> [Finding] {
            collection.filter { $0.value.count >= minimum }.sorted {
                let a = $0.value.count + $0.value.sources.count
                let b = $1.value.count + $1.value.sources.count
                return a == b ? $0.key < $1.key : a > b
            }.prefix(limit).map { term, count in
                let sourceURLs = count.sources.sorted { $0.absoluteString < $1.absoluteString }.map(\.absoluteString)
                return Finding(group: group, title: term, value: "\(count.count) Vorkommen · \(count.sources.count) Seiten",
                               source: count.firstSource, confidence: .probable,
                               detail: detail + "\n" + sourceURLs.joined(separator: "\n"))
            }
        }
        return ["de", "en"].flatMap { language -> [Finding] in
            guard let collected = terms[language] else { return [] }
            let label = language == "de" ? "Deutsch" : "Englisch"
            return rows(collected.words, group: "Extrahierte Keywords · " + label, limit: 20, minimum: 2,
                        detail: "Lokale Lemmatisierung · Häufigkeit im redaktionellen Inhalt")
                + rows(collected.pairs, group: "Wortkombinationen · " + label, limit: 14, minimum: 2,
                       detail: "Wortkombinationen in der Schreibweise der Website")
                + rows(collected.themes, group: "Thematische Schwerpunkte · " + label, limit: 12, minimum: 1,
                       detail: "Überschriften aus dem redaktionellen Inhalt")
        }
    }

    private static let boilerplate = try! NSRegularExpression(
        pattern: #"\b(?:all rights reserved|alle rechte vorbehalten|email(?:en)? protected|e-mail geschützt|gründ(?:er|erin) von|co-founder of|founder of)\b|©|[\w.+-]+@[\w.-]+\.[a-z]{2,}"#,
        options: .caseInsensitive
    )

    private static let stop = Set("""
    aber alle allem allen aller alles als also am an andere auch auf aus bei bis bist da damit dann das dass dein dem den
    denn der des die dies diese dieser doch dort durch ein eine einem einen einer eines er es euch für gegen gibt haben hat
    hier hin ich ihm ihn ihr ihre im in ist jeder jene kann kein können man mehr mein mich mit muss nach nicht noch nur ob
    ohne oder schon sehr sein seine selbst sich sie sind so sonst über um und uns unser unter vom von vor war was weil
    weiter welche wenn wer werden wie wieder wir wird wo wurde zu zum zur jetzt dein deine unsere ihre diese days
    a about above after all also am an and any are as at be been before being below both but by can could did do does
    down during each either for from further had has have having he her here him his how i if in into is it its may me
    more most must my no not now of off on once only or other our out over own same shall she should so some such than
    that the their them then there these they this those through to too under until up use very was we were what when
    where which while who will with would you your get learn read click cookie cookies privacy datenschutz impressum rights rechts recht reserved vorbehalten protected email emailen e-mail
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
