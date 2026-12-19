import Foundation

func organizationName(_ value: String) -> String {
    value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .replacingOccurrences(of: #"\b(?:gmbh|ug|ag|inc|ltd|llc|limited|corp|corporation)\b"#, with: "", options: .regularExpression)
        .filter { $0.isLetter || $0.isNumber }
}

func registrableHint(_ host: String) -> String {
    // Search label only. Infrastructure resolves the DNS zone and consults authoritative RDAP.
    let parts = host.lowercased().split(separator: ".").map(String.init)
    let multi = ["co.uk", "org.uk", "com.au", "co.nz", "co.jp", "com.br", "co.in", "com.cn"]
    let suffix = parts.suffix(2).joined(separator: ".")
    return parts.dropLast(multi.contains(suffix) ? 2 : 1).last ?? host
}

enum CompanyAnalyzer {
    static let trackedFields = [
        "Unternehmensname", "Rechtsform", "Geschäftsführung", "Gründer", "Gründungsjahr", "Unternehmenssitz",
        "Anschrift", "Handelsregisternummer", "Registergericht", "Umsatzsteuer-ID", "Branche", "Geschäftsmodell",
        "E-Mail", "Telefon", "Beteiligungen", "Finanzinformationen", "Investoren", "Partnerschaften"
    ]

    static func analyze(_ pages: [HTMLPage]) -> [Finding] {
        var output: [Finding] = []
        let legalPattern = #"GmbH\s*&\s*Co\.?\s*KG|UG\s*\(haftungsbeschränkt\)|GmbH|gGmbH|Limited|Inc\.?|LLC|Ltd\.?|AG|KG|e\.\s*K\.|e\.\s*V\.|B\.V\.|S\.A\.|SAS|PLC"#
        for page in pages {
            let role = pageRole(page.http.url)
            let evidenceText = page.paragraphs.joined(separator: "\n")
            let legal = role == .imprint
            let contact = legal || [.contact, .about, .privacy, .press].contains(role)
            func add(_ title: String, _ value: String?, _ detail: String, confidence: Confidence = .confirmed, link: URL? = nil) {
                guard let value, !value.cleaned.isEmpty, value.count <= 750 else { return }
                output.append(Finding(group: "Unternehmensprofil", title: title, value: value.cleaned,
                                      source: page.source, confidence: confidence, detail: detail, link: link))
            }
            for object in page.jsonLD {
                let types = (object["@type"] as? [String]) ?? (object["@type"] as? String).map { [$0] } ?? []
                guard types.contains(where: {
                    ["Organization", "Corporation", "LocalBusiness", "ProfessionalService", "OnlineStore",
                     "Store", "NGO", "EducationalOrganization"].contains($0.split(separator: "/").last.map(String.init) ?? $0)
                }) else { continue }
                if let url = object["url"] as? String, let other = page.resolve(url)?.host(),
                   other.replacingOccurrences(of: "www.", with: "") != page.http.url.host()?.replacingOccurrences(of: "www.", with: "") {
                    continue
                }
                let legalName = object["legalName"] as? String
                let name = legalName ?? object["name"] as? String
                add("Unternehmensname", name, "JSON-LD · \(legalName == nil ? "name" : "legalName")",
                    confidence: legalName == nil ? .probable : .confirmed)
                if let name { add("Rechtsform", capture("\\b(" + legalPattern + ")$", in: name), "JSON-LD · Organisationsname") }
                add("Gründungsjahr", (object["foundingDate"] as? String).flatMap { capture(#"^(\d{4})"#, in: $0) }, "JSON-LD · foundingDate")
                add("Branche", object["industry"] as? String, "JSON-LD · industry")
                add("E-Mail", object["email"] as? String, "JSON-LD · email")
                add("Telefon", object["telephone"] as? String, "JSON-LD · telephone")
                add("Umsatzsteuer-ID", object["vatID"] as? String, "JSON-LD · vatID")
                add("Anschrift", address(object["address"]), "JSON-LD · address")
                add("Unternehmenssitz", (object["address"] as? [String: Any])?["addressLocality"] as? String, "JSON-LD · addressLocality")
                for (title, key) in [("Gründer", "founder"), ("Beteiligungen", "subOrganization"), ("Investoren", "funder"),
                                     ("Partnerschaften", "sponsor"), ("Geschäftsführung", "ceo")] {
                    for name in names(object[key]) { add(title, name, "JSON-LD · \(key)") }
                }
            }
            if legal {
                if let owner = capture(#"(?m)^[\t ]*([^\n:]{2,85}?),?\s+Inh\.?\s+([^\n]{3,90})$"#, in: evidenceText, group: 2),
                   let brand = capture(#"(?m)^[\t ]*([^\n:]{2,85}?),?\s+Inh\.?\s+([^\n]{3,90})$"#, in: evidenceText) {
                    add("Unternehmensname", brand + " · Inh. " + owner, "Betreiberangabe im Impressum")
                    add("Rechtsform", "Einzelunternehmen", "Aus der Betreiberangabe „Inh.“ abgeleitet", confidence: .probable)
                } else if let name = capture("(?m)^([\\p{L}\\p{N}][^\\n:]{1,100}?\\s+(?:" + legalPattern + "))(?=[,.]?(?:\\s*$|\\s*[,|]))", in: evidenceText) {
                    add("Unternehmensname", name, "Namenszeile im Impressum")
                    add("Rechtsform", capture("\\s(" + legalPattern + ")$", in: name), "Rechtsformzusatz im Impressum")
                }
                let register = capture(#"\b((?:HRB|HRA|GnR|PR|VR|GsR)\s*\d+[A-Z]?(?:\s+[A-Z]{1,3}\b)?)"#, in: evidenceText)
                add("Handelsregisternummer", register, "Registernummer im Impressum")
                add("Registergericht", capture(#"(?:Registergericht|Amtsgericht)[: \t]+((?:Amtsgericht\s+)?[^\n,;]{2,70})"#, in: evidenceText),
                    "Registerangabe im Impressum")
                add("Umsatzsteuer-ID", capture(#"(?:Umsatzsteuer[^\n]*|USt[.-]?\s*(?:IdNr|ID)[^\n]*|VAT\s*(?:ID|No)[^\n]*)[: \n\t]+([A-Z]{2}[ \t]?[0-9][A-Z0-9]{6,12})\b"#, in: evidenceText),
                    "Umsatzsteuerangabe im Impressum")
                let street = capture(#"(?m)^([^\n]{2,80}(?:straße|strasse|str\.|weg|platz|allee|gasse|ring|damm|ufer|chaussee)\s+\d+[a-z]?)\s*\n\s*([0-9]{5}\s+[^\n,]{2,60})"#, in: evidenceText)
                let city = capture(#"(?m)^([0-9]{5}\s+[^\n,]{2,60})$"#, in: evidenceText)
                if let street, let city {
                    add("Anschrift", "\(street), \(city)", "Anschrift im Impressum")
                    add("Unternehmenssitz", String(city.dropFirst(5)).cleaned, "Ort der veröffentlichten Anschrift", confidence: .probable)
                }
                add("Geschäftsführung", capture(#"(?m)^(?:Geschäftsführ(?:ung|er(?:in)?)|Managing Director|Vertreten durch)[: \t\n]+([^\n:]{3,100})"#, in: evidenceText),
                    "Vertretungsangabe im Impressum")
            }
            if contact {
                for email in uniqueMatches(#"(?:mailto:)?\b([\w.%+\-]+@[\w.\-]+\.[A-Z]{2,})\b"#, text: evidenceText).prefix(4) {
                    add("E-Mail", email, "Veröffentlichte Kontaktangabe")
                }
                for phone in uniqueMatches(#"(?:Telefon|Tel\.?|Phone)[: \t]+(\+?[0-9][0-9 ()/\-]{6,23})"#, text: evidenceText).prefix(3) {
                    add("Telefon", phone, "Veröffentlichte Kontaktangabe")
                }
                add("Gründungsjahr", capture(#"\b(?:gegründet\s+(?:im Jahr\s+)?|(?:founded|established)\s+in\s+)((?:18|19|20)\d{2})\b"#, in: evidenceText),
                    "Textstelle der Website", confidence: .probable)
            }
            if [.about, .press, .contact].contains(role) || page.http.url.path().split(separator: "/").count <= 1 {
                for founder in founders(in: page.contentBlocks.map(\.text)) {
                    add("Gründer", founder.name, "Explizite Selbstbeschreibung · " + founder.evidence)
                }
            }
            if role == .partners {
                for partner in partners(on: page) {
                    add("Partnerschaften", partner.name, partner.detail, confidence: partner.confidence, link: partner.url)
                }
            }
        }
        let grouped = Dictionary(grouping: output, by: \.title)
        let singleton: Set<String> = ["Unternehmensname", "Rechtsform", "Gründungsjahr", "Handelsregisternummer", "Umsatzsteuer-ID"]
        output = trackedFields.flatMap { title -> [Finding] in
            var seen: Set<String> = []
            let ordered = grouped[title, default: []].sorted {
                $0.confidence == .confirmed && $1.confidence != .confirmed
            }
            let entries = ordered.filter { seen.insert($0.value.folding(options: .caseInsensitive, locale: nil)).inserted }
            let direct = entries.filter { $0.confidence == .confirmed }
            if singleton.contains(title), direct.count > 1 {
                let forms = Set(direct.map { title == "Unternehmensname" ? organizationName($0.value) : $0.value.lowercased().filter { $0.isLetter || $0.isNumber } })
                if forms.count > 1 {
                    return entries.map {
                        var entry = $0
                        if entry.confidence == .confirmed { entry.confidence = .conflicting }
                        return entry
                    }
                }
            }
            return entries
        }
        return output
    }

    static func complete(_ facts: [Finding], home: HTMLPage, research: [Finding]) -> [Finding] {
        var facts = facts
        for (field, topic) in [("Geschäftsmodell", "Geschäftsmodell"), ("Finanzinformationen", "Finanzierung & Finanzen"),
                               ("Investoren", "Finanzierung & Finanzen"), ("Partnerschaften", "Partnerschaften")] {
            guard !facts.contains(where: { $0.title == field }), field != "Investoren",
                  let candidate = research.first(where: { $0.group == topic && $0.confidence == .probable }) else { continue }
            facts.append(Finding(group: "Unternehmensprofil", title: field, value: candidate.value, source: candidate.source,
                                 confidence: .probable, detail: "Thematisch passender Textbeleg"))
        }
        let present = Set(facts.map(\.title))
        facts += trackedFields.filter { !present.contains($0) }.map {
            unavailable("Weitere Angaben", $0, "In den ausgewerteten Quellen nicht belegt", source: home.source)
        }
        let host = home.http.url.host() ?? ""
        let german = host.hasSuffix(".de") || home.first("html")?["lang"]?.hasPrefix("de") == true
        let name = facts.first { $0.title == "Unternehmensname" && $0.confidence != .unavailable }?.value ?? registrableHint(host)
        let register = german ? URL(string: "https://www.handelsregister.de/")!
            : (host.hasSuffix(".uk") ? endpoint("https://find-and-update.company-information.service.gov.uk/search/companies", ["q": name])
               : URL(string: "https://e-justice.europa.eu/topics/registers-business-insolvency-land/business-registers-search-company-eu/general-information-find-company_en")!)
        facts.append(unavailable("Weitere Quellen", "Unternehmensregister",
                                 "Recherche im öffentlichen Register öffnen · \(name)",
                                 source: nil))
        facts[facts.count - 1].link = register
        return facts
    }

    static func founders(in blocks: [String]) -> [(name: String, evidence: String)] {
        let word = #"\p{Lu}[\p{L}\p{M}'’.-]{1,34}"#
        let name = word + "(?:\\s+(?:(?:von|van|de|da)\\s+)?" + word + "){1,3}"
        let role = #"(?i:(?:mitgründer(?:in)?|co[- ]?founder|gründer(?:in)?|founder)(?=\b))"#
        let patterns = [
            "(?m)^\\s*(" + name + ")\\s*[,|–—-]\\s*" + role,
            "(?m)^\\s*" + role + "(?:in)?\\s*[:–—-]?\\s+(" + name + ")(?=[.,;]|$|\\s+(?:of|von|at)\\b)"
        ].compactMap { try? NSRegularExpression(pattern: $0) }
        let roleOnly = try! NSRegularExpression(pattern: "^" + role + #"(?:(?:\s+(?:of|von|at)\s+|\s*[,·&|–—-]\s*)[^.!?]{1,65})?$"#)
        let personOnly = try! NSRegularExpression(pattern: "^" + name + "$")
        var output: [(String, String)] = []
        var seen: Set<String> = []
        for (index, text) in blocks.enumerated() where text.count < 150 {
            let range = NSRange(text.startIndex..., in: text)
            for pattern in patterns {
                guard let match = pattern.firstMatch(in: text, range: range), let person = Range(match.range(at: 1), in: text) else { continue }
                let candidate = String(text[person]).trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if seen.insert(candidate.lowercased()).inserted { output.append((candidate, text)) }
            }
            if index > 0, roleOnly.firstMatch(in: text, range: range) != nil {
                let previous = blocks[index - 1]
                if previous.count < 90, personOnly.firstMatch(in: previous, range: NSRange(previous.startIndex..., in: previous)) != nil,
                   seen.insert(previous.lowercased()).inserted {
                    output.append((previous, previous + " · " + text))
                }
            }
        }
        return output
    }

    private struct Partner {
        let name: String
        let url: URL?
        let detail: String
        let confidence: Confidence
    }

    private static func partners(on page: HTMLPage) -> [Partner] {
        let parent = page.http.url.path().split(separator: "/")
        let roleIndex = routeLanguage(page.http.url) == nil ? 0 : 1
        guard parent.count == roleIndex + 1 else { return [] }
        var seen: Set<String> = []
        var rows: [Partner] = []
        func add(_ raw: String, url: URL, detail: String, confidence: Confidence) {
            let name = raw.cleaned
            let lower = name.lowercased()
            guard (2...100).contains(name.count), name.contains(where: \.isLetter),
                  !["partner werden", "mehr erfahren", "learn more", "official partner", "offizieller partner",
                    "partnerschaften", "affiliate", "partner", "website"].contains(lower),
                  seen.insert(lower).inserted else { return }
            rows.append(Partner(name: name, url: url, detail: detail, confidence: confidence))
        }
        func detailPage(_ url: URL) -> Bool {
            let path = url.path().split(separator: "/")
            let index = routeLanguage(url) == nil ? 0 : 1
            return sameOrigin(url, page.http.url) && pageRole(url) == .partners && path.count == index + 2
                && !(path.last?.contains("affiliate") ?? false)
        }
        for link in page.contentLinks where detailPage(link.url) {
            let lower = link.label.lowercased()
            let official = ["offizieller partner", "offizielle partnerin", "official partner"].contains(where: lower.contains)
            if let heading = link.heading, !lower.contains("affiliate") || official {
                add(heading, url: link.url, detail: official ? "Als offizieller Partner auf der Website aufgeführt"
                    : "Partnerprofil auf der Unternehmenswebsite", confidence: official ? .confirmed : .probable)
            }
        }
        for object in page.jsonLD {
            let item = object["item"] as? [String: Any]
            guard object["@type"] as? String == "ListItem",
                  let name = (object["name"] ?? item?["name"]) as? String,
                  let raw = (object["url"] ?? item?["url"] ?? object["item"]) as? String,
                  let url = page.resolve(raw), detailPage(url) else { continue }
            add(name, url: url, detail: "Strukturierter Eintrag im Partnerverzeichnis", confidence: .probable)
        }
        for link in page.contentLinks where !sameOrigin(link.url, page.http.url) {
            guard let heading = link.heading else { continue }
            let section = link.section?.lowercased() ?? ""
            let label = link.label.lowercased()
            let official = ["offizieller partner", "official partner"].contains(where: label.contains)
            let partnerSection = section.range(
                of: #"partner|kooperation|organisationen.{0,30}arbeiten|organizations.{0,24}work with|shelters.{0,24}work with"#,
                options: .regularExpression
            ) != nil
            let website = ["website besuchen", "visit website", "visit site", "zur website"].contains(where: label.contains)
            guard !section.contains("affiliate"), official || (partnerSection && website) else { continue }
            add(heading, url: link.url, detail: official ? "Als offizieller Partner auf der Website verlinkt"
                : "Organisation im Abschnitt „" + (link.section ?? "Partner") + "“", confidence: .confirmed)
        }
        return Array(rows.prefix(25))
    }

    private static func address(_ raw: Any?) -> String? {
        if let string = raw as? String { return string }
        guard let object = raw as? [String: Any] else { return nil }
        return ["streetAddress", "postalCode", "addressLocality", "addressRegion", "addressCountry"]
            .compactMap { object[$0] as? String }.joined(separator: ", ")
    }

    private static func names(_ value: Any?) -> [String] {
        if let name = value as? String { return [name] }
        if let object = value as? [String: Any] { return (object["name"] as? String).map { [$0] } ?? [] }
        if let array = value as? [Any] { return array.flatMap { names($0) } }
        return []
    }
}

func uniqueMatches(_ pattern: String, text: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
    var seen: Set<String> = []
    return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
        guard $0.numberOfRanges > 1, let range = Range($0.range(at: 1), in: text) else { return nil }
        let value = String(text[range]).cleaned
        return seen.insert(value.lowercased()).inserted ? value : nil
    }
}
