import Foundation
import NaturalLanguage

struct OpenResearch: Sendable {
    var company: [Finding] = []
    var research: [Finding] = []
    var externalLinks: [SiteLink] = []
    var people: [ProfessionalProfile] = []
    var finances: [Finding] = []
    var relations: [Finding] = []
}

enum ResearchAnalyzer {
    private static let topics: [(title: String, regex: String)] = [
        ("Geschäftsmodell", #"\b(subscription|freemium|pricing|license fees|business model|abonnement|geschäftsmodell|monatlich|jährlich|pro tarif)\b"#),
        ("Produkte & Dienstleistungen", #"\b(products?|services?|platform|software|features?|produkte?|dienstleistungen?|plattform|funktionen?)\b"#),
        ("Zielgruppen", #"\b(designed for|built for|for businesses|for teams|for pet owners|for developers|richtet sich an|für unternehmen|für teams|für tierhalter|für hunde und katzen|für entwickler|zielgruppe)\b"#),
        ("Wettbewerber", #"\b(competitors?|vergleich mit|konkurrenz|wettbewerber|alternative to|alternativen zu|app.vergleich|compares to)\b"#),
        ("Unternehmensgeschichte", #"\b(founded|established in|company history|gegründet|gründung|unternehmensgeschichte|unsere geschichte)\b"#),
        ("Finanzierung & Finanzen", #"\b(raised|funding round|series [a-e]|seed funding|revenue|annual reports?|investors?|finanzierungsrunde|investoren?|umsatz|jahresabschluss|geschäftsbericht)\b"#),
        ("Presse & Entwicklungen", #"\b(press release|we launched|we announce|pressemitteilung|angekündigt|neu erschienen|veröffentlicht am)\b"#),
        ("Partnerschaften", #"\b(in partnership with|partnered with|strategic partnership|partnerschaft mit|strategische partnerschaft|in zusammenarbeit mit|unsere partner)\b"#)
    ]

    static func local(_ pages: [HTMLPage]) -> [Finding] {
        var findings: [Finding] = []
        if let page = pages.first, let description = page.meta("description") ?? page.meta("og:description"),
           !description.cleaned.isEmpty {
            findings.append(Finding(group: "Selbstdarstellung", title: "Website-Beschreibung", value: description,
                                    source: page.source, detail: "Meta-Description der Unternehmenswebsite"))
        }
        let relevance = pages.sorted {
            let a = priority(SiteLink(url: $0.http.url, label: $0.title))
            let b = priority(SiteLink(url: $1.http.url, label: $1.title))
            return min(a, 3) > min(b, 3)
        }.filter { page in
            !["impressum", "imprint", "privacy", "datenschutz"].contains(where: page.http.url.path().lowercased().contains)
        }
        for topic in topics {
            guard let regex = try? NSRegularExpression(pattern: topic.regex, options: .caseInsensitive) else { continue }
            var seen: Set<String> = []
            for page in relevance {
                let fragments = page.contentBlocks.prefix(160).map(\.text)
                var pageCount = 0
                for text in fragments where (32...900).contains(text.count) {
                    let range = NSRange(text.startIndex..., in: text)
                    guard regex.firstMatch(in: text, range: range) != nil,
                          seen.insert(text.lowercased()).inserted else { continue }
                    findings.append(Finding(group: topic.title, title: page.title.isEmpty ? "Website-Auszug" : page.title,
                                            value: String(text.prefix(420)), source: page.source, confidence: .probable,
                                            detail: "Thematisch zugeordneter Originaltext der Website"))
                    pageCount += 1
                    if pageCount == 2 || seen.count == 5 { break }
                }
                if seen.count >= 5 { break }
            }
        }
        return findings
    }

    static func complete(_ local: [Finding], _ external: [Finding], home: HTMLPage, name: String) -> [Finding] {
        var findings = external + local
        for topic in topics where !findings.contains(where: {
            $0.group == topic.title && $0.confidence != .unavailable
        }) {
            findings.append(unavailable(topic.title, "Quellenlage", "In der Stichprobe konnten keine passenden Belege zugeordnet werden."))
        }
        let url = endpoint("https://www.google.com/search", ["q": "\"\(String(name.prefix(100)))\" \(home.http.url.host() ?? "")"])
        var lookup = unavailable("Weitere Quellen", "Öffentliche Websuche", "Suche im Browser öffnen")
        lookup.link = url
        findings.append(lookup)
        return findings
    }

    private struct Search: Decodable {
        struct Item: Decodable { let id: String }
        let search: [Item]?
    }

    static func external(pages: [HTMLPage], facts: [Finding], http: HTTP) async -> OpenResearch {
        guard let home = pages.first else { return OpenResearch() }
        let host = home.http.url.host() ?? ""
        let first = facts.first { $0.title == "Unternehmensname" && [.confirmed, .probable].contains($0.confidence) }?.value
        let label = first.flatMap { capture(#"^(.+?)[\s,·–—-]+Inh\."#, in: $0) }
            ?? home.meta("og:site_name") ?? first ?? registrableHint(host)
        let brand = label.replacingOccurrences(
            of: #"(?i)\s+(?:gmbh(?:\s*&\s*co\.?\s*kg)?|gag|ag|inc\.?|ltd\.?|llc|corporation|limited)$"#,
            with: "", options: .regularExpression
        ).cleaned
        var seenPress: Set<URL> = []
        let cited = pages.filter { pageRole($0.http.url) == .press }.flatMap { page in
            page.contentLinks.compactMap { link -> Finding? in
                guard !sameOrigin(link.url, home.http.url),
                      isContent(link.url), link.url.scheme == "https",
                      let target = publicationURL(link.url) else { return nil }
                let context = [link.heading, link.label].compactMap { $0 }.joined(separator: " ").lowercased()
                let labels = ["artikel lesen", "zum artikel", "zum bericht", "read article", "read the article", "read more",
                              "pressebericht", "press coverage", "view article"]
                let namesCompany = matchBrand(brand, in: context)
                let category = FootprintAnalyzer.category(link, home: home)
                guard category == nil || category == "Presseportal",
                      labels.contains(where: context.contains) || namesCompany,
                      seenPress.insert(target).inserted else { return nil }
                return Finding(group: "Presse-Recherche", title: link.heading ?? link.label,
                               value: target.host() ?? target.absoluteString, source: page.source, confidence: .probable,
                               detail: "Von der Unternehmenspresse verlinkt", link: target)
            }
        }
        let linked = Array(cited.prefix(3))
        async let entities = wiki(brand: brand, host: host, home: home, http: http)
        async let press = news(brand: brand, http: http)
        async let linkedArticles = readArticles(linked, brand: brand, http: http)
        var result = await entities
        let search = await press
        let fromSearch = search.filter { hit in
            guard let url = hit.link, let url = publicationURL(url) else { return false }
            return !seenPress.contains(url) && url.host() != host && url.host()?.hasSuffix("." + host) != true
        }
        let articleRows = await linkedArticles
        let additional = Array(fromSearch.prefix(max(0, 3 - linked.count)))
        let extraArticles = await readArticles(additional, brand: brand, http: http)
        let wikipedia = await encyclopedia(result.research, preferGerman: home.first("html")?["lang"]?.hasPrefix("de") == true, http: http)
        let verifiedArticles = articleRows + extraArticles
        result.research += wikipedia + verifiedArticles
        let resolved = Set(verifiedArticles.compactMap { $0.confidence != .unavailable ? $0.link : nil }.compactMap(publicationURL))
        result.research += (linked + search).filter { row in
            row.link.flatMap(publicationURL).map { !resolved.contains($0) } ?? true
        }
        return result
    }

    private static func publicationURL(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), url.scheme == "https",
              !url.path().isEmpty, url.path() != "/" else { return nil }
        parts.fragment = nil
        let retained = (parts.queryItems ?? []).filter {
            !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name.lowercased())
        }
        parts.queryItems = retained.isEmpty ? nil : retained.sorted { $0.name < $1.name }
        return parts.url
    }

    private static func matchBrand(_ brand: String, in text: String) -> Bool {
        guard brand.count >= 3 else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: brand)
        return text.range(of: "(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}\\p{N}])",
                          options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func readArticles(_ rows: [Finding], brand: String, http: HTTP) async -> [Finding] {
        await withTaskGroup(of: (Int, Finding?).self) { group in
            for (index, row) in rows.enumerated() {
                group.addTask { (index, await readArticle(row, brand: brand, http: http)) }
            }
            var output: [(Int, Finding?)] = []
            for await row in group { output.append(row) }
            return output.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    private static func readArticle(_ finding: Finding, brand: String, http: HTTP) async -> Finding? {
        guard let url = finding.link, let clean = publicationURL(url) else { return nil }
        let base = origin(clean)
        let robotsURL = base.appending(path: "robots.txt")
        let name = clean.host() ?? "Pressequelle"
        var source = Source(name: name, url: clean)
        let group = "Unabhängige Pressequellen"
        do {
            let response = try await http.fetch(robotsURL, maxBytes: 120_000, within: base, timeout: 5)
            let policy = Robots(response.successful ? response.text : "")
            guard (response.successful || [404, 410].contains(response.status)), policy.allows(clean) else {
                return unavailable(group, finding.title, "Der Verlag erlaubt den automatischen Artikelabruf hier nicht.",
                                   source: Source(name: name + " · robots.txt", url: robotsURL, retrievedAt: response.date))
            }
            let article = try await http.fetch(clean, maxBytes: 420_000, within: base, pathAllowed: policy.allows, timeout: 6)
            source = Source(name: name, url: article.url, retrievedAt: article.date)
            guard article.successful else { throw AnalysisError.status(article.status) }
            let page = HTMLPage(article)
            let title = page.meta("og:title") ?? page.title
            let snippets = page.contentBlocks.filter { $0.tag == "p" && $0.text.count > 40 && matchBrand(brand, in: $0.text) }
            let summary = page.meta("description") ?? page.meta("og:description")
            let corroborating = summary.flatMap { matchBrand(brand, in: $0) ? $0 : nil }
            let excerpt = snippets.first?.text ?? corroborating
            guard matchBrand(brand, in: title) || excerpt != nil else {
                return unavailable(group, finding.title, "Die Zugehörigkeit konnte im verfügbaren Artikeltext nicht belegt werden.", source: source)
            }
            if page.jsonLD.contains(where: { ($0["isAccessibleForFree"] as? Bool) == false }) {
                return unavailable(group, title, "Der Artikel ist als zugangsbeschränkt gekennzeichnet.", source: source)
            }
            let shortExcerpt = excerpt.map { String($0.split(whereSeparator: \.isWhitespace).prefix(24).joined(separator: " ").prefix(220)) }
            return Finding(group: group, title: title.isEmpty ? finding.title : title,
                           value: shortExcerpt ?? "Unternehmensname in der veröffentlichten Überschrift",
                           source: source, confidence: .probable,
                           detail: shortExcerpt == nil ? "Veröffentlichte Überschrift geprüft" : "Namensnennung im veröffentlichten Artikeltext oder Beschreibungstext",
                           link: clean)
        } catch { return unavailable(group, finding.title, error.localizedDescription, source: source) }
    }

    private struct Extract: Decodable {
        struct Query: Decodable {
            struct Page: Decodable { let title: String; let extract: String? }
            let pages: [Page]?
        }
        let query: Query?
    }

    private static func encyclopedia(_ records: [Finding], preferGerman: Bool, http: HTTP) async -> [Finding] {
        let links = records.compactMap(\.link).filter { ["de.wikipedia.org", "en.wikipedia.org"].contains($0.host()) }
        let preferred = preferGerman ? "de.wikipedia.org" : "en.wikipedia.org"
        guard let link = links.first(where: { $0.host() == preferred }) ?? links.first,
              let host = link.host() else { return [] }
        let title = link.lastPathComponent.replacingOccurrences(of: "_", with: " ")
        let url = endpoint("https://\(host)/w/api.php", [
            "action": "query", "prop": "extracts", "titles": title, "exintro": "1", "explaintext": "1",
            "exchars": "550", "redirects": "1", "format": "json", "formatversion": "2"
        ])
        let source = Source(name: "Wikipedia", url: link)
        do {
            let response = try await http.fetch(url, maxBytes: 180_000, timeout: 6)
            let data = try response.json(Extract.self)
            guard let record = data.query?.pages?.first, let extract = record.extract, !extract.cleaned.isEmpty else {
                return [unavailable("Unabhängige Referenzen", "Wikipedia-Auszug", "Kein Einleitungstext abrufbar", source: source)]
            }
            return [Finding(group: "Unabhängige Referenzen", title: record.title, value: extract.cleaned,
                            source: Source(name: source.name, url: source.url, retrievedAt: response.date),
                            confidence: .probable, detail: "Wikipedia-Einleitung · CC BY-SA · Zuordnung über Wikidata")]
        } catch { return [unavailable("Unabhängige Referenzen", "Wikipedia-Auszug", error.localizedDescription, source: source)] }
    }

    private static func wiki(brand: String, host: String, home: HTMLPage, http: HTTP) async -> OpenResearch {
        let language = home.first("html")?["lang"]?.lowercased().hasPrefix("de") == true ? "de" : "en"
        let url = endpoint("https://www.wikidata.org/w/api.php", [
            "action": "wbsearchentities", "search": brand, "language": language,
            "uselang": language, "format": "json", "limit": "5", "type": "item"
        ])
        var result = OpenResearch()
        let source = Source(name: "Wikidata-Suche", url: url)
        do {
            let search = try await http.fetch(url, maxBytes: 120_000, timeout: 7).json(Search.self).search ?? []
            let ids = search.map(\.id).filter { $0.range(of: #"^Q\d+$"#, options: .regularExpression) != nil }
            guard !ids.isEmpty else {
                result.research.append(unavailable("Offene Daten", "Wikidata", "Kein Eintrag zur Suchbezeichnung", source: source))
                return result
            }
            let url = endpoint("https://www.wikidata.org/w/api.php", [
                "action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": "labels|descriptions|claims|sitelinks",
                "languages": language + "|en", "sitefilter": "dewiki|enwiki", "format": "json"
            ])
            let response = try await http.fetch(url, maxBytes: 900_000, timeout: 7)
            let entities = try entityResponse(response)
            for id in ids {
                guard let entity = entities[id], let claims = entity["claims"] as? [String: [[String: Any]]],
                      statements(claims, "P856").compactMap({ $0 as? String }).contains(where: {
                        guard let officialHost = URL(string: $0)?.host()?.lowercased() else { return false }
                        return officialHost.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
                            == host.lowercased().replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
                      }) else { continue }
                let entityURL = URL(string: "https://www.wikidata.org/wiki/" + id)!
                let entitySource = Source(name: "Wikidata", url: entityURL, retrievedAt: response.date)
                let label = localized(entity, "labels", language: language) ?? brand
                result.research.append(Finding(group: "Offene Daten", title: label,
                                               value: localized(entity, "descriptions", language: language) ?? "Eintrag mit passender offizieller Website",
                                               source: entitySource, confidence: .probable))
                if let sites = entity["sitelinks"] as? [String: [String: Any]] {
                    for code in ["de", "en"] {
                        if let title = sites[code + "wiki"]?["title"] as? String,
                           let target = URL(string: "https://\(code).wikipedia.org/wiki/")?.appending(path: title.replacingOccurrences(of: " ", with: "_")) {
                            result.research.append(Finding(group: "Offene Daten", title: "Wikipedia · \(code.uppercased())", value: title,
                                                           source: entitySource, confidence: .probable, link: target))
                        }
                    }
                }
                for (property, base) in [("P2002", "https://x.com/"), ("P2003", "https://www.instagram.com/"),
                                         ("P2013", "https://www.facebook.com/"), ("P4264", "https://www.linkedin.com/company/"),
                                         ("P2397", "https://www.youtube.com/channel/")] {
                    for handle in statements(claims, property).compactMap({ $0 as? String }).prefix(3) {
                        if let link = URL(string: base)?.appending(path: handle) {
                            result.externalLinks.append(SiteLink(url: link, label: handle))
                        }
                    }
                }
                if let date = (statements(claims, "P571").first as? [String: Any])?["time"] as? String,
                   let year = capture(#"^\+(\d{4})"#, in: date) {
                    result.company.append(Finding(group: "Offene Unternehmensdaten", title: "Gründungsjahr", value: year,
                                                  source: entitySource, confidence: .probable, detail: "Wikidata · P571"))
                }
                let relationFields = [("P112", "Gründer"), ("P159", "Unternehmenssitz"), ("P452", "Branche"),
                                      ("P169", "Geschäftsführung"), ("P355", "Beteiligungen"), ("P1454", "Rechtsform")]
                let fields = relationFields.flatMap { key, title in
                    statements(claims, key).compactMap { ($0 as? [String: Any])?["id"] as? String }
                        .prefix(5).map { (title, $0, key) }
                }
                let relations = Array(Set(fields.map { $0.1 })).sorted().prefix(24)
                if !relations.isEmpty {
                    let url = endpoint("https://www.wikidata.org/w/api.php", [
                        "action": "wbgetentities", "ids": relations.joined(separator: "|"),
                        "props": "labels", "languages": language + "|en", "format": "json"
                    ])
                    if let response = try? await http.fetch(url, maxBytes: 180_000, timeout: 7),
                       let entities = try? entityResponse(response) {
                        for (title, key, property) in fields {
                            guard let entity = entities[key], let value = localized(entity, "labels", language: language) else { continue }
                            result.company.append(Finding(group: "Offene Unternehmensdaten", title: title, value: value,
                                                          source: entitySource, confidence: .probable, detail: "Wikidata · \(property)"))
                        }
                    }
                }
                if let amounts = claims["P2139"] {
                    for statement in amounts.suffix(4) where statement["rank"] as? String != "deprecated" {
                        guard let value = snakValue(statement["mainsnak"] as? [String: Any]) as? [String: Any],
                              let amount = value["amount"] as? String else { continue }
                        let currency = (value["unit"] as? String)?.split(separator: "/").last.map(String.init)
                        let currencies = ["Q4917": "USD", "Q4916": "EUR", "Q25224": "GBP"]
                        let qualifiers = statement["qualifiers"] as? [String: [[String: Any]]]
                        let time = (snakValue(qualifiers?["P585"]?.first) as? [String: Any])?["time"] as? String
                        let year = time.flatMap { capture(#"^\+(\d{4})"#, in: $0) }
                        let formatted = [amount.trimmingCharacters(in: CharacterSet(charactersIn: "+")),
                                         currency.map { currencies[$0] ?? $0 }, year].compactMap { $0 }.joined(separator: " · ")
                        result.company.append(Finding(group: "Offene Unternehmensdaten", title: "Finanzinformationen",
                                                      value: "Umsatz · " + formatted, source: entitySource,
                                                      confidence: .probable, detail: "Wikidata · P2139"))
                    }
                }
                return result
            }
            result.research.append(unavailable("Offene Daten", "Wikidata", "Kein Suchtreffer mit passender offizieller Website", source: source))
        } catch {
            result.research.append(unavailable("Offene Daten", "Wikidata", error.localizedDescription, source: source))
        }
        return result
    }

    private static func entityResponse(_ response: HTTPPage) throws -> [String: [String: Any]] {
        guard response.successful else { throw AnalysisError.status(response.status) }
        guard !response.truncated else { throw AnalysisError.tooLarge }
        guard let container = try JSONSerialization.jsonObject(with: response.body) as? [String: Any],
              let entities = container["entities"] as? [String: [String: Any]] else { throw AnalysisError.invalidResponse }
        return entities
    }

    private static func localized(_ entity: [String: Any], _ key: String, language: String) -> String? {
        let map = entity[key] as? [String: [String: String]]
        return (map?[language] ?? map?["en"])?["value"]
    }

    private static func snakValue(_ snak: [String: Any]?) -> Any? {
        (snak?["datavalue"] as? [String: Any])?["value"]
    }

    private static func statements(_ claims: [String: [[String: Any]]], _ key: String) -> [Any] {
        (claims[key] ?? []).filter { $0["rank"] as? String != "deprecated" }
            .compactMap { snakValue($0["mainsnak"] as? [String: Any]) }
    }

    private struct News: Decodable {
        struct Article: Decodable { let url: String; let title: String; let seendate: String?; let domain: String? }
        let articles: [Article]?
    }

    private static func news(brand: String, http: HTTP) async -> [Finding] {
        let query = String(brand.filter { $0.isLetter || $0.isNumber || $0.isWhitespace }.cleaned.prefix(95))
        guard query.count >= 3 else { return [] }
        let url = endpoint("https://api.gdeltproject.org/api/v2/doc/doc", [
            "query": "\"\(query)\"", "mode": "ArtList", "format": "json", "timespan": "3m", "maxrecords": "12", "sort": "DateDesc"
        ])
        let source = Source(name: "GDELT Pressesuche", url: url)
        do {
            let response = try await http.fetch(url, maxBytes: 240_000, timeout: 8)
            let news = try response.json(News.self)
            var seen: Set<URL> = []
            let rows = (news.articles ?? []).compactMap { article -> Finding? in
                guard let link = URL(string: article.url), isWebURL(link), seen.insert(link).inserted else { return nil }
                let date = article.seendate.map { String($0.prefix(8)) }
                let metadata = [article.domain, date].compactMap { $0 }.joined(separator: " · ")
                return Finding(group: "Presse-Recherche", title: article.title, value: metadata.isEmpty ? link.absoluteString : metadata,
                               source: Source(name: "GDELT Pressesuche", url: url, retrievedAt: response.date),
                               confidence: .probable, detail: "Suchtreffer nach Bezeichnung. Identität und Artikelinhalt sind ungeprüft.", link: link)
            }
            return rows.isEmpty ? [unavailable("Presse-Recherche", "GDELT", "Keine Treffer im abgefragten Zeitraum (3 Monate)", source: source)] : rows
        } catch { return [unavailable("Presse-Recherche", "GDELT", error.localizedDescription, source: source)] }
    }
}
