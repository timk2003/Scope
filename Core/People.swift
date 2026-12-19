import Foundation

enum PeopleAnalyzer {
    private static let namePattern = #"^[\p{Lu}][\p{L}\p{M}.’'-]{1,39}(?:[ -](?:[\p{Lu}][\p{L}\p{M}.’'-]{1,39}|von|van|de|del|al)){1,5}$"#
    private static let rolePattern = #"\b(?:Co[- ]?Founder|Founder|Gründer(?:in)?|Mitgründer(?:in)?|Inhaber(?:in)?|Owner|Geschäftsführ(?:er(?:in)?|ung)|Managing Director|Chief (?:Executive|Technology|Financial|Operating|Marketing|Product) Officer|CEO|CTO|CFO|COO|CMO|Vorstand(?:svorsitzende[r]?)?|Head of [\p{L} ]{2,25}|Director of [\p{L} ]{2,25}|Press Officer|Pressekontakt|Ansprechpartner(?:in)?|Teammitglied)\b"#

    static func analyze(site: Site, company: [Finding], external: OpenResearch, http: HTTP) async -> [ProfessionalProfile] {
        let home = site.home
        var profiles = external.people.filter { validName($0.name) }
        let companyName = company.first { $0.title == "Unternehmensname" && $0.confidence == .confirmed }?.value
        func insert(_ name: String, evidence: [Finding], photo: URL? = nil, source: Source, identity: URL? = nil) {
            guard validName(name), !evidence.isEmpty else { return }
            let matching = profiles.indices.filter { index in
                let current = profiles[index]
                let thisLinks = Set(evidence.compactMap(identityLink))
                let otherLinks = Set(current.evidence.compactMap(identityLink))
                if !thisLinks.isEmpty && !otherLinks.isEmpty && thisLinks.isDisjoint(with: otherLinks) {
                    return identity?.absoluteString == current.id
                }
                let sameCompanyRole = evidence.contains { row in
                    row.title == "Rolle" && ["Gründer", "Geschäftsführung"].contains(row.value)
                        && current.roles.contains { $0.value == row.value && $0.origin == .external }
                }
                return identity?.absoluteString == current.id || !thisLinks.isDisjoint(with: otherLinks)
                    || (normalized(name) == normalized(current.name) && (
                        current.roles.contains { $0.source?.url == source.url }
                        || sameCompanyRole || (thisLinks.isEmpty && otherLinks.isEmpty
                            && current.roles.contains { companyHost($0.source?.url ?? source.url) == companyHost(home.http.url) }
                            && companyHost(source.url) == companyHost(home.http.url))))
            }
            if matching.count == 1, let index = matching.first {
                profiles[index].evidence = personEvidence(profiles[index].evidence + evidence)
                if profiles[index].photoURL == nil {
                    profiles[index].photoURL = photo
                    profiles[index].photoSource = photo == nil ? nil : source
                }
            } else if matching.isEmpty {
                let key = identity?.absoluteString ?? evidence.compactMap(identityLink).first?.absoluteString
                    ?? source.url.absoluteString + "#" + normalized(name)
                guard !profiles.contains(where: { $0.id == key }) else { return }
                profiles.append(ProfessionalProfile(id: key, name: name, evidence: personEvidence(evidence),
                                                    photoURL: photo, photoSource: photo == nil ? nil : source))
            }
        }
        for item in company where item.confidence == .confirmed {
            guard let source = item.source, companyHost(source.url) == companyHost(home.http.url) else { continue }
            let pairs: [(String, String)]
            switch item.title {
            case "Gründer", "Geschäftsführung": pairs = [(item.value, item.title)]
            case "Unternehmensname":
                pairs = capture(#" · Inh\. (.+)$"#, in: item.value).map { [($0, "Inhaber")] } ?? []
            default: continue
            }
            for (name, role) in pairs {
                insert(name, evidence: [Finding(group: "Berufliches Profil", title: "Rolle", value: role,
                                                source: source, detail: item.detail, origin: .firstParty)], source: source)
            }
        }
        for page in site.pages where ![.privacy, .terms].contains(pageRole(page.http.url)) {
            let objects = Array(page.jsonLD.prefix(650))
            func resolved(_ object: [String: Any]) -> [String: Any] {
                guard let id = object["@id"] as? String else { return object }
                return objects.first { ($0["@id"] as? String) == id && $0["name"] != nil } ?? object
            }
            var candidates: [([String: Any], String)] = []
            for org in objects where belongs(org, to: home, page: page, name: companyName) {
                for (field, role) in [("founder", "Gründer"), ("employee", "Teammitglied"), ("ceo", "Geschäftsführung")] {
                    for item in schemaObjects(org[field]).prefix(20) {
                        let person = resolved(item)
                        let types = schemaTypes(person)
                        if types.isEmpty || types.contains("Person") { candidates.append((person, role)) }
                    }
                }
            }
            for person in objects where schemaTypes(person).contains("Person") {
                if schemaObjects(person["worksFor"]).map(resolved).contains(where: { belongs($0, to: home, page: page, name: companyName) }) {
                    candidates.append((person, "Teammitglied"))
                }
            }
            for (person, role) in candidates.prefix(35) {
                guard let name = schemaLabel(person["name"]), validName(name) else { continue }
                var rows = [Finding(group: "Berufliches Profil", title: "Rolle", value: role, source: page.source,
                                    detail: "JSON-LD", origin: .firstParty)]
                for (field, title) in [("jobTitle", "Position"), ("alumniOf", "Ausbildung"), ("knowsAbout", "Schwerpunkte")] {
                    let values = schemaStrings(person[field]) + schemaObjects(person[field]).compactMap { schemaLabel($0) }
                    for value in values.prefix(6) where !value.isEmpty && value.count <= 160 {
                        rows.append(Finding(group: "Berufliches Profil", title: title, value: value, source: page.source,
                                            detail: "JSON-LD · " + field, origin: .firstParty))
                    }
                }
                let biography = person["description"] as? String
                if let biography, let safe = professionalExcerpt(biography) {
                    rows.append(Finding(group: "Berufliches Profil", title: "Berufliche Biografie", value: safe,
                                        source: page.source, detail: "JSON-LD · description", origin: .firstParty))
                }
                let URLs = schemaStrings(person["sameAs"]) + schemaStrings(person["url"])
                for raw in URLs.prefix(8) {
                    guard let link = page.resolve(raw), let profile = profileLink(link, company: home.http.url) else { continue }
                    rows.append(Finding(group: "Berufliches Profil", title: profile, value: link.absoluteString,
                                        source: page.source, link: link, origin: .firstParty))
                }
                let image = (person["image"] as? String) ?? (person["image"] as? [String: Any])?["url"] as? String
                let explicitID = (person["@id"] as? String).flatMap {
                    URL(string: $0, relativeTo: page.http.url)?.absoluteURL
                }.flatMap { isWebURL($0) ? $0 : nil }
                insert(name, evidence: rows, photo: image.flatMap(page.resolve), source: page.source, identity: explicitID)
            }
            if [.about, .contact, .press].contains(pageRole(page.http.url)) {
                let blocks = page.contentBlocks.filter { $0.text.count <= 160 }
                for (heading, description) in zip(blocks, blocks.dropFirst()).prefix(180) {
                    guard ["h2", "h3", "h4", "h5"].contains(heading.tag), validName(heading.text),
                          description.tag == "p", let position = capture("(" + rolePattern + ")", in: description.text),
                          description.text.count <= 110 else { continue }
                    let row = Finding(group: "Berufliches Profil", title: "Position", value: position,
                                      source: page.source, detail: "Öffentliches Teamprofil", origin: .firstParty)
                    let namedImages = page.all("img").filter {
                        $0.isContent && $0["alt"].map { exact(heading.text, in: $0) } == true
                    }
                    let photo = namedImages.count == 1 ? namedImages.first?["src"].flatMap(page.resolve) : nil
                    insert(heading.text, evidence: [row], photo: photo, source: page.source)
                }
            }
        }

        // A press headline is linked only when both the full name and the organization are present.
        if let companyName {
            let brand = companyName.components(separatedBy: " · Inh. ").first ?? companyName
            for index in profiles.indices {
                for article in external.research where article.group == "Unabhängige Pressequellen"
                    && article.confidence != .unavailable && exact(profiles[index].name, in: article.title)
                    && exact(brand, in: article.title + " " + article.value) {
                    var mention = Finding(group: "Berufliches Profil", title: "Presseerwähnung", value: article.title,
                                          source: article.source, confidence: .probable, link: article.link, origin: .external)
                    mention.detail = "Vollständiger Name und Unternehmen im Quellenbeleg"
                    profiles[index].evidence = personEvidence(profiles[index].evidence + [mention])
                }
            }
        }
        if let companyName, let source = company.first(where: { $0.value == companyName })?.source {
            for index in profiles.indices {
                profiles[index].evidence.append(Finding(group: "Berufliches Profil", title: "Unternehmen",
                                                        value: companyName, source: source, origin: .firstParty))
            }
        }
        for index in profiles.indices.filter({ profiles[$0].photoURL != nil }).prefix(3) {
            guard !Task.isCancelled, let url = profiles[index].photoURL, sameOrigin(url, home.http.url), site.robots.allows(url),
                  let response = try? await http.fetch(url, maxBytes: 420_000, within: origin(home.http.url),
                                                       pathAllowed: site.robots.allows, timeout: 4),
                  response.successful, !response.truncated else { continue }
            profiles[index].photo = SiteIcon.thumbnail(response.body)
        }
        return Array(profiles.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.prefix(32))
    }

    static func belongs(_ object: [String: Any], to home: HTMLPage, page: HTMLPage, name: String?) -> Bool {
        let types = Set(schemaTypes(object))
        if !types.isEmpty && types.isDisjoint(with: ["Organization", "Corporation", "LocalBusiness", "ProfessionalService",
                                                    "OnlineStore", "Store", "NGO", "EducationalOrganization"]) { return false }
        let label = schemaLabel(object["legalName"] ?? object["name"])
        if let url = (object["url"] as? String).flatMap(page.resolve) {
            guard companyHost(url) == companyHost(home.http.url) else { return false }
            if let name, let label {
                let org = organizationName(name.components(separatedBy: " · Inh. ").first ?? name)
                return organizationName(label) == org || url.path() == "/" || url == home.http.url
            }
            return !types.isEmpty
        }
        guard let label, let name else { return false }
        return organizationName(label) == organizationName(name.components(separatedBy: " · Inh. ").first ?? name)
    }

    static func profileLink(_ url: URL, company: URL) -> String? {
        let host = companyHost(url) ?? ""
        let path = url.path().split(separator: "/")
        if host == "linkedin.com", path.count >= 2, path.first == "in" { return "LinkedIn" }
        if host == "github.com", path.count == 1 { return "GitHub" }
        if host == "orcid.org", path.count == 1 { return "ORCID" }
        if host == "wikidata.org", path.count == 2, path.first == "wiki" { return "Wikidata" }
        if host == companyHost(company) {
            return path.count > 1 && path.contains(where: { ["team", "people", "autoren", "staff", "leadership"].contains($0) })
                ? "Berufliches Profil" : nil
        }
        if !["facebook.com", "instagram.com", "x.com", "twitter.com", "tiktok.com", "youtube.com", "linkedin.com"].contains(host) {
            return "Berufliche Website"
        }
        return nil
    }

    static func exact(_ phrase: String, in text: String) -> Bool {
        guard phrase.count >= 3 else { return false }
        return capture("(?<![\\p{L}\\p{N}])(" + NSRegularExpression.escapedPattern(for: phrase) + ")(?![\\p{L}\\p{N}])", in: text) != nil
    }

    static func validName(_ name: String) -> Bool {
        guard name.range(of: namePattern, options: .regularExpression) != nil else { return false }
        let words = name.lowercased().split(separator: " ")
        return words.allSatisfy { !["team", "gmbh", "inc", "company", "unser", "unsere", "our", "the", "meet", "about"].contains($0) }
    }

    private static func normalized(_ name: String) -> String {
        name.cleaned.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    private static func identityLink(_ row: Finding) -> URL? {
        guard ["LinkedIn", "GitHub", "ORCID", "Wikidata", "Berufliches Profil"].contains(row.title),
              let link = row.link, var parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
        parts.query = nil
        parts.fragment = nil
        if let host = companyHost(link) { parts.host = host }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        return parts.url
    }

    private static func personEvidence(_ rows: [Finding]) -> [Finding] {
        Array(uniqueFindings(rows).prefix(28))
    }

    private static func professionalExcerpt(_ text: String) -> String? {
        let cleaned = text.cleaned
        guard cleaned.count <= 750, !cleaned.contains("@"),
              cleaned.range(of: #"\b(?:private?|personal address|zu hause|geburtsdatum|date of birth|wohnhaft)\b|(?:\+\d[\d ()-]{6,}\d)"#,
                            options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let professional = #"\b(?:career|experience|founded|works at|served as|leadership|studied|beruf|studierte|gründete|leitung|arbeitet|erfahrung|engineer|entwickler|ceo|cto)\b"#
        return cleaned.range(of: professional, options: [.regularExpression, .caseInsensitive]) == nil ? nil : cleaned
    }
}
