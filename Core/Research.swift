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
        async let github = linkedGitHub(home: home, pages: pages, http: http)
        async let entities = wiki(brand: brand, host: host, home: home, http: http)
        async let press = news(brand: brand, http: http)
        async let linkedArticles = readArticles(linked, brand: brand, company: home.http.url, http: http)
        var result = await entities
        let search = await press
        let fromSearch = search.filter { hit in
            guard let url = hit.link, let url = publicationURL(url) else { return false }
            return !seenPress.contains(url) && url.host() != host && url.host()?.hasSuffix("." + host) != true
        }
        let articleRows = await linkedArticles
        let additional = Array(fromSearch.prefix(max(0, 3 - linked.count)))
        let extraArticles = await readArticles(additional, brand: brand, company: home.http.url, http: http)
        let wikipedia = await encyclopedia(result.research, preferGerman: home.first("html")?["lang"]?.hasPrefix("de") == true, http: http)
        let verifiedArticles = articleRows + extraArticles
        let githubRows = await github
        result.research += wikipedia + verifiedArticles + githubRows
        let resolved = Set(verifiedArticles.compactMap { $0.confidence != .unavailable ? $0.link : nil }.compactMap(publicationURL))
        result.research += (linked + search).filter { row in
            row.link.flatMap(publicationURL).map { !resolved.contains($0) } ?? true
        }
        result.research = uniqueFindings(result.research)
        return result
    }

    private struct GitHubOrganization: Decodable {
        let login: String
        let html_url: URL
        let blog: String?
        let public_repos: Int
    }

    private static func linkedGitHub(home: HTMLPage, pages: [HTMLPage], http: HTTP) async -> [Finding] {
        let links = pages.flatMap(\.links).map(\.url)
        guard let link = links.first(where: { url in
            companyHost(url) == "github.com" && url.path().split(separator: "/").count == 1
                && url.lastPathComponent.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,38}$"#, options: .regularExpression) != nil
        }), let endpoint = URL(string: "https://api.github.com/orgs/")?.appending(path: link.lastPathComponent) else { return [] }
        let source = Source(name: "GitHub API", url: endpoint)
        do {
            let response = try await http.fetch(endpoint, maxBytes: 120_000, timeout: 5)
            let organization = try response.json(GitHubOrganization.self)
            guard companyHost(organization.html_url) == "github.com",
                  organization.login.caseInsensitiveCompare(link.lastPathComponent) == .orderedSame,
                  let blog = organization.blog.flatMap({ try? webURL($0) }),
                  companyHost(blog) == companyHost(home.http.url) else {
                return [unavailable("Unabhängige Referenzen", "GitHub", "Keine Rückverlinkung auf die Unternehmensdomain belegt.", source: source)]
            }
            return [Finding(group: "Unabhängige Referenzen", title: "GitHub-Organisation", value: organization.login,
                            source: Source(name: source.name, url: endpoint, retrievedAt: response.date),
                            detail: L10n.format("Öffentliche Repositories: %@", String(organization.public_repos)),
                            link: organization.html_url, origin: .external)]
        } catch { return [unavailable("Unabhängige Referenzen", "GitHub", error.localizedDescription, source: source)] }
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

    private static func readArticles(_ rows: [Finding], brand: String, company: URL, http: HTTP) async -> [Finding] {
        await withTaskGroup(of: (Int, Finding?).self) { group in
            for (index, row) in rows.enumerated() {
                group.addTask { (index, await readArticle(row, brand: brand, company: company, http: http)) }
            }
            var output: [(Int, Finding?)] = []
            for await row in group { output.append(row) }
            return output.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    private static func readArticle(_ finding: Finding, brand: String, company: URL, http: HTTP) async -> Finding? {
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
            let linkedByCompany = finding.detail == "Von der Unternehmenspresse verlinkt"
            let officialLink = page.contentLinks.contains { link in
                companyHost(link.url) == companyHost(company) && companyHost(link.url) != companyHost(article.url)
            }
            let titleAndText = matchBrand(brand, in: title) && excerpt != nil
            let identitySupported = linkedByCompany || officialLink || (titleAndText && brand.count >= 5)
            guard identitySupported, matchBrand(brand, in: title) || excerpt != nil else {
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
                           link: clean, origin: .external)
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
                                      ("P169", "Geschäftsführung"), ("P355", "Beteiligungen"), ("P1454", "Rechtsform"),
                                      ("P749", "Muttergesellschaft"), ("P127", "Eigentümer"), ("P1716", "Marke"),
                                      ("P1056", "Verbundenes Produkt")]
                let fields = relationFields.flatMap { key, title in
                    entityIDs(claims, key, currentOnly: key == "P169" || key == "P749").prefix(5).map { (title, $0, key) }
                }
                let relations = Array(Set(fields.map { $0.1 })).sorted().prefix(28)
                if let labels = await wikidataEntities(Array(relations), properties: "labels", language: language, http: http) {
                    var people: [(id: String, name: String, role: String)] = []
                    for (title, key, property) in fields {
                        guard let item = labels[key], let value = localized(item, "labels", language: language) else { continue }
                        let detail = "Wikidata · " + property
                        let link = URL(string: "https://www.wikidata.org/wiki/" + key)
                        let row = Finding(group: "Offene Unternehmensdaten", title: title, value: value,
                                          source: entitySource, confidence: .probable, detail: detail, link: link, origin: .external)
                        result.company.append(row)
                        if ["P112", "P169"].contains(property) { people.append((key, value, title)) }
                        if ["P355", "P749", "P127", "P1716", "P1056"].contains(property) {
                            result.relations.append(Finding(group: "Unternehmensbeziehungen", title: title, value: value,
                                                           source: entitySource, confidence: .probable, detail: detail,
                                                           link: link, origin: .external))
                        }
                    }
                    result.people = await personRecords(Array(people.prefix(8)), companySource: entitySource,
                                                        companyID: id, language: language, http: http)
                }
                for value in statements(claims, "P856").compactMap({ $0 as? String }) {
                    if let link = URL(string: value), isWebURL(link), companyHost(link) != companyHost(home.http.url) {
                        result.relations.append(Finding(group: "Unternehmensbeziehungen", title: "Weitere offizielle Website",
                                                       value: link.absoluteString, source: entitySource, confidence: .probable,
                                                       link: link, origin: .external))
                    }
                }
                result.finances = financialStatements(claims, entityID: id, source: entitySource)
                result.company += result.finances.filter { $0.title == "Umsatz" }.map {
                    Finding(group: "Offene Unternehmensdaten", title: "Finanzinformationen", value: "Umsatz · " + $0.value,
                            source: $0.source, confidence: $0.confidence, detail: $0.detail, link: $0.link, origin: .external)
                }
                return result
            }
            result.research.append(unavailable("Offene Daten", "Wikidata", "Kein Suchtreffer mit passender offizieller Website", source: source))
        } catch {
            result.research.append(unavailable("Offene Daten", "Wikidata", error.localizedDescription, source: source))
        }
        return result
    }

    private static func wikidataEntities(_ ids: [String], properties: String, language: String, http: HTTP) async -> [String: [String: Any]]? {
        guard !ids.isEmpty else { return nil }
        let url = endpoint("https://www.wikidata.org/w/api.php", [
            "action": "wbgetentities", "ids": ids.joined(separator: "|"), "props": properties,
            "languages": language + "|en", "format": "json"
        ])
        guard let response = try? await http.fetch(url, maxBytes: 650_000, timeout: 6) else { return nil }
        return try? entityResponse(response)
    }

    private static func entityIDs(_ claims: [String: [[String: Any]]], _ property: String, currentOnly: Bool = false) -> [String] {
        (claims[property] ?? []).filter { statement in
            guard statement["rank"] as? String != "deprecated" else { return false }
            if currentOnly, let qualifiers = statement["qualifiers"] as? [String: [[String: Any]]], qualifiers["P582"] != nil {
                return false
            }
            return true
        }.compactMap { (snakValue($0["mainsnak"] as? [String: Any]) as? [String: Any])?["id"] as? String }
            .filter { $0.range(of: #"^Q[0-9]+$"#, options: .regularExpression) != nil }
    }

    private static func personRecords(_ references: [(id: String, name: String, role: String)], companySource: Source,
                                      companyID: String, language: String, http: HTTP) async -> [ProfessionalProfile] {
        let group = Dictionary(grouping: references, by: \.id)
        let identities = group.keys.sorted()
        let people = await wikidataEntities(identities, properties: "claims", language: language, http: http) ?? [:]
        let relations = [("P69", "Ausbildung"), ("P108", "Dokumentierter Arbeitgeber"), ("P39", "Dokumentierte Position"),
                         ("P106", "Beruf"), ("P101", "Schwerpunkte")]
        let roleIDs = identities.flatMap { id -> [String] in
            guard let claims = people[id]?["claims"] as? [String: [[String: Any]]] else { return [] }
            return relations.flatMap { key, _ in Array(entityIDs(claims, key).prefix(3)) }
        }
        let labels = await wikidataEntities(Array(Set(roleIDs)).sorted().prefix(24).map { $0 },
                                             properties: "labels", language: language, http: http) ?? [:]
        return identities.compactMap { id in
            guard let refs = group[id], let person = refs.first, PeopleAnalyzer.validName(person.name),
                  let url = URL(string: "https://www.wikidata.org/wiki/" + id) else { return nil }
            let source = Source(name: "Wikidata", url: url)
            func fact(_ field: String, _ value: String, source: Source, link: URL? = nil, detail: String? = nil) -> Finding {
                Finding(group: "Berufliches Profil", title: field, value: value, source: source,
                        confidence: .probable, detail: detail, link: link, origin: .external)
            }
            var evidence = refs.map { fact("Rolle", $0.role, source: companySource) }
            evidence.append(fact("Wikidata", url.absoluteString, source: companySource, link: url))
            if let claims = people[id]?["claims"] as? [String: [[String: Any]]] {
                let types = entityIDs(claims, "P31")
                guard types.isEmpty || types.contains("Q5") else { return nil }
                for (field, title) in relations {
                    for claim in (claims[field] ?? []).filter({ $0["rank"] as? String != "deprecated" }).prefix(3) {
                        guard let key = (snakValue(claim["mainsnak"] as? [String: Any]) as? [String: Any])?["id"] as? String,
                              key != companyID, let item = labels[key], let label = localized(item, "labels", language: language) else { continue }
                        let start = qualifierYear(claim, "P580")
                        let end = qualifierYear(claim, "P582")
                        let period = [start, end].compactMap { $0 }.joined(separator: " – ")
                        let fieldTitle = end == nil ? title
                            : (field == "P108" ? "Früherer Arbeitgeber" : (field == "P39" ? "Frühere Position" : title))
                        evidence.append(fact(fieldTitle, label, source: source, link: URL(string: "https://www.wikidata.org/wiki/" + key),
                                             detail: (["Wikidata", field] + (period.isEmpty ? [] : [period])).joined(separator: " · ")))
                    }
                }
                for raw in statements(claims, "P856").compactMap({ $0 as? String }).prefix(3) {
                    if let site = URL(string: raw), isWebURL(site), let type = PeopleAnalyzer.profileLink(site, company: companySource.url) {
                        evidence.append(fact(type, site.absoluteString, source: source, link: site))
                    }
                }
                for (property, base, title) in [("P6634", "https://www.linkedin.com/in/", "LinkedIn"), ("P2037", "https://github.com/", "GitHub")] {
                    if let handle = statements(claims, property).first as? String,
                       handle.range(of: #"^[A-Za-z0-9_.-]{2,100}$"#, options: .regularExpression) != nil,
                       let link = URL(string: base)?.appending(path: handle) {
                        evidence.append(fact(title, link.absoluteString, source: source, link: link, detail: "Wikidata · " + property))
                    }
                }
            }
            return ProfessionalProfile(id: url.absoluteString, name: person.name, evidence: evidence)
        }
    }

    private static func qualifierYear(_ claim: [String: Any], _ property: String) -> String? {
        let qualifiers = claim["qualifiers"] as? [String: [[String: Any]]]
        let time = (snakValue(qualifiers?[property]?.first) as? [String: Any])?["time"] as? String
        return time.flatMap { capture(#"^\+(\d{4})"#, in: $0) }
    }

    private static func financialStatements(_ claims: [String: [[String: Any]]], entityID: String, source: Source) -> [Finding] {
        let metrics = [("P2139", "Umsatz"), ("P2295", "Jahresüberschuss"), ("P1128", "Mitarbeiterzahl")]
        let currencyCodes = ["Q4917": "USD", "Q4916": "EUR", "Q25224": "GBP", "Q25344": "CHF",
                             "Q1104069": "JPY", "Q131309": "CAD", "Q259502": "AUD"]
        var result: [Finding] = []
        for (property, label) in metrics {
            for statement in (claims[property] ?? []).filter({ $0["rank"] as? String != "deprecated" }).suffix(5) {
                guard let quantity = snakValue(statement["mainsnak"] as? [String: Any]) as? [String: Any],
                      let raw = quantity["amount"] as? String,
                      let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) else { continue }
                let unit = (quantity["unit"] as? String)?.split(separator: "/").last.map(String.init)
                let currency = unit.flatMap { currencyCodes[$0] }
                let period = qualifierYear(statement, "P585")
                    ?? [qualifierYear(statement, "P580"), qualifierYear(statement, "P582")].compactMap { $0 }.joined(separator: " – ")
                let metadata = [period.isEmpty ? "Bezugszeitraum nicht veröffentlicht" : period,
                                property != "P1128" && currency == nil ? "Währung nicht eindeutig belegt" : nil]
                    .compactMap { $0 }.joined(separator: " · ")
                let identifier = (statement["id"] as? String).map { $0.replacingOccurrences(of: "$", with: "-") }
                let link = identifier.flatMap { URL(string: "https://www.wikidata.org/wiki/" + entityID + "#" + $0) }
                let references = (statement["references"] as? [[String: Any]] ?? []).flatMap { item -> [String] in
                    guard let snaks = item["snaks"] as? [String: [[String: Any]]] else { return [] }
                    return (snaks["P854"] ?? []).compactMap { snakValue($0) as? String }
                }
                let reference = references.compactMap { URL(string: $0) }.first { isWebURL($0) }
                let value = [NSDecimalNumber(decimal: amount).stringValue, currency].compactMap { $0 }.joined(separator: " ")
                result.append(Finding(group: "Unternehmenskennzahlen", title: label, value: value, source: source,
                                      confidence: .probable, detail: metadata + " · Wikidata " + property,
                                      link: reference ?? link, origin: .external))
            }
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
