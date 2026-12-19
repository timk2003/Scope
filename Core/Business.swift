import Foundation

enum BusinessAnalyzer {
    private static let signals: [(String, String)] = [
        ("Abonnements", #"\b(subscription|abo(?:nnement)?|recurring billing|monatliches? abo|monthly billing|billed annually)\b"#),
        ("Kostenloser Tarif", #"\b(free (?:plan|tier|forever)|kostenlos(?:er|es)? (?:tarif|basisversion)|dauerhaft kostenlos)\b"#),
        ("Testzeitraum", #"\b(free trial|trial for \d+ days|try.{0,30}free for \d+ days|\d+ tage (?:lang )?(?:kostenlos|gratis)|kostenlos testen)\b"#),
        ("Lifetime-Angebot", #"\b(lifetime (?:access|deal|license)|lebenslang(?:e[rs]?)? (?:lizenz|zugang)|einmalkauf|one[- ]time purchase)\b"#),
        ("Rabattaktion", #"\b(?:\d{1,2}\s*%\s*(?:off|rabatt|discount)|(?:save|spare)\s+\d{1,2}\s*%|rabattcode|discount code)\b"#),
        ("B2B-Ausrichtung", #"\b(for businesses|for enterprises|for companies|für unternehmen|business.to.business|b2b)\b"#),
        ("B2C-Ausrichtung", #"\b(for consumers|für privatkunden|business.to.consumer|b2c)\b"#)
    ]
    private static let period = #"(?i)\b((?:per|pro|je)\s+(?:month|year|monat|jahr)|monthly|yearly|annually|monatlich|jährlich|one[- ]time|einmalig)\b|(/\s*(?:mo(?:nth)?|yr|year|monat|jahr)\b)"#
    private static let numericPrice = #"(?<![\p{L}\p{N}.,])(?:(EUR|USD|GBP|CHF|CAD|AUD|€|£|\$)\s*([0-9]{1,6}(?:[.,]\d{1,2})?)|([0-9]{1,6}(?:[.,]\d{1,2})?)\s*(EUR|USD|GBP|CHF|CAD|AUD|€|£|\$))(?![\p{L}\p{N}])"#

    static func analyze(site: Site, company: [Finding], research: [Finding], external: OpenResearch) -> Intelligence {
        let home = site.home
        var output = Intelligence()
        output.finances = external.finances
        output.relations = external.relations
        let companyName = company.first { $0.title == "Unternehmensname" && $0.confidence == .confirmed }?.value
        func row(_ section: String, _ field: String, _ value: String, source: Source, link: URL? = nil,
                 confidence: Confidence = .confirmed, detail: String? = nil) -> Finding {
            Finding(group: section, title: field, value: value, source: source, confidence: confidence,
                    detail: detail, link: link, origin: .firstParty)
        }
        let companyFields = Set(["Geschäftsmodell", "Branche"])
        for var item in company where companyFields.contains(item.title) && item.confidence != .unavailable {
            item.origin = companyHost(item.source?.url ?? home.http.url) == companyHost(home.http.url) ? .firstParty : .external
            output.business.append(item)
        }
        for item in research where item.confidence != .unavailable && ["Produkte & Dienstleistungen", "Zielgruppen"].contains(item.group) {
            guard let source = item.source, companyHost(source.url) == companyHost(home.http.url) else { continue }
            output.business.append(row(item.group, item.group, item.value, source: source, confidence: .probable))
        }
        for item in company where item.confidence != .unavailable {
            guard let source = item.source else { continue }
            if ["Beteiligungen", "Partnerschaften"].contains(item.title),
               (item.title != "Partnerschaften" || item.detail != "Thematisch passender Textbeleg"), item.value.count <= 160 {
                output.relations.append(row("Unternehmensbeziehungen", item.title, item.value, source: source, link: item.link,
                                            confidence: item.confidence, detail: item.detail))
            }
            if item.title == "Investoren", item.value.count <= 130, item.detail != "Thematisch passender Textbeleg" {
                output.finances.append(row("Finanzierung", item.title, item.value, source: source, link: item.link,
                                           confidence: .probable, detail: item.detail))
            }
        }
        let financialNews = [
            ("Finanzierungsmeldung", #"\b(?:funding round|series [a-e]|seed funding|raised [\d$€£]|finanzierungsrunde|venture capital|accelerator|incubator|inkubator|förderung)\b"#),
            ("Übernahmehinweis", #"\b(?:acquisition|acquired|merger|übernahme|übernommen|fusion)\b"#)
        ]
        for article in research where article.group == "Unabhängige Pressequellen" && article.confidence != .unavailable {
            guard let source = article.source else { continue }
            for (title, pattern) in financialNews
                where capture(pattern, in: article.title + " " + article.value, group: 0) != nil {
                let item = Finding(group: "Finanzierung", title: title, value: article.title, source: source,
                                   confidence: .probable, detail: article.value, link: article.link, origin: .external)
                output.finances.append(item)
                if title == "Übernahmehinweis" {
                    output.relations.append(Finding(group: "Unternehmensbeziehungen", title: title, value: article.title,
                                                    source: source, confidence: .probable, detail: article.value,
                                                    link: article.link, origin: .external))
                }
            }
        }
        for page in site.pages where !pageRole(page.http.url).legal {
            let role = pageRole(page.http.url)
            let objects = page.jsonLD
            if let language = page.first("html")?["lang"]?.cleaned, language.count <= 30 {
                output.business.append(row("Sprachen & Märkte", "Sprache", language, source: page.source))
            }
            for target in page.all("link") where target["rel"]?.lowercased() == "alternate" {
                if let code = target["hreflang"], code != "x-default", code.count <= 20,
                   let url = target["href"].flatMap(page.resolve), companyHost(url) == companyHost(home.http.url) {
                    output.business.append(row("Sprachen & Märkte", "Sprachversion", code, source: page.source, link: url))
                }
            }
            for object in objects.prefix(650) {
                let types = Set(schemaTypes(object))
                let offerOwner = !types.isDisjoint(with: ["Product", "Service", "SoftwareApplication", "WebApplication", "MobileApplication"])
                if offerOwner, let name = schemaLabel(object), !name.isEmpty, name.count <= 170 {
                    let target = (object["url"] as? String).flatMap(page.resolve)
                    output.business.append(row("Produkte & Dienstleistungen", "Produkt oder Dienstleistung", name,
                                               source: page.source, link: target, detail: "JSON-LD"))
                    let features = schemaStrings(object["featureList"]) + schemaObjects(object["additionalProperty"]).compactMap { property in
                        schemaLabel(property["name"]).map { name in
                            [name, schemaLabel(property["value"])].compactMap { $0 }.joined(separator: " · ")
                        }
                    }
                    for feature in features.prefix(12) where (2...130).contains(feature.count) {
                        output.business.append(row("Produktmerkmale", "Veröffentlichtes Produktmerkmal", name + " · " + feature,
                                                   source: page.source, link: target, detail: "JSON-LD"))
                    }
                    for offer in schemaObjects(object["offers"]).prefix(15) {
                        output.offers += parseOffers(offer, name: schemaLabel(offer["name"]) ?? name, page: page, link: target)
                    }
                }
                if role == .pricing, types.contains("Offer"), let name = schemaLabel(object["itemOffered"] ?? object["name"]),
                   name.count <= 170 {
                    output.offers += parseOffers(object, name: name, page: page, link: nil)
                }
                guard PeopleAnalyzer.belongs(object, to: home, page: page, name: companyName) else { continue }
                for key in ["areaServed", "availableLanguage"] {
                    let values = schemaStrings(object[key]) + schemaObjects(object[key]).compactMap { schemaLabel($0) }
                    for value in values.prefix(12) {
                        output.business.append(row("Sprachen & Märkte", key == "areaServed" ? "Zielmarkt" : "Sprache",
                                                   value, source: page.source, detail: "JSON-LD · " + key))
                    }
                }
                for (key, label) in [("parentOrganization", "Muttergesellschaft"), ("subOrganization", "Tochterorganisation"),
                                     ("brand", "Marke"), ("sponsor", "Sponsor"), ("memberOf", "Mitgliedschaft"),
                                     ("department", "Unternehmenseinheit")] {
                    for entity in schemaObjects(object[key]).prefix(15) {
                        guard let name = schemaLabel(entity), !name.isEmpty, name.count <= 140 else { continue }
                        output.relations.append(row("Unternehmensbeziehungen", label, name, source: page.source,
                                                    link: (entity["url"] as? String).flatMap(page.resolve), detail: "JSON-LD · " + key))
                    }
                    if let name = object[key] as? String, name.count <= 140 {
                        output.relations.append(row("Unternehmensbeziehungen", label, name, source: page.source, detail: "JSON-LD · " + key))
                    }
                }
                if let count = schemaObjects(object["numberOfEmployees"]).first,
                   let exact = decimal(count["value"]) {
                    let period = (count["valueReference"] as? String) ?? "Bezugszeitraum nicht veröffentlicht"
                    output.finances.append(row("Unternehmenskennzahlen", "Mitarbeiterzahl", NSDecimalNumber(decimal: exact).stringValue,
                                               source: page.source, detail: period))
                } else if let exact = decimal(object["numberOfEmployees"]) {
                    output.finances.append(row("Unternehmenskennzahlen", "Mitarbeiterzahl", NSDecimalNumber(decimal: exact).stringValue,
                                               source: page.source, detail: "Bezugszeitraum nicht veröffentlicht"))
                }
            }

            let blocks = page.contentBlocks.prefix(250)
            if role == .pricing {
                output.offers += pricingCards(page)
            }
            if role == .products, let segment = page.http.url.path().split(separator: "/").last,
               ["features", "funktionen", "leistungen", "services"].contains(segment) {
                for block in blocks.filter({ ["h2", "h3"].contains($0.tag) && (4...95).contains($0.text.count) }).prefix(10) {
                    output.business.append(row("Produktmerkmale", "Überschrift der Funktionsseite", block.text,
                                               source: page.source, confidence: .probable))
                }
            }
            for (field, pattern) in signals {
                if let block = blocks.first(where: { $0.text.count <= 430 && capture(pattern, in: $0.text, group: 0) != nil }) {
                    output.business.append(row("Monetarisierung & Zielgruppen", field, block.text, source: page.source, confidence: .probable))
                }
            }
            for link in page.links.prefix(450) {
                let text = (link.label + " " + link.url.path()).lowercased()
                let labels: [(String, PageRole?, String)] = [
                    ("Preisseite", .pricing, #"\b(?:pricing|preise|tarife)\b"#),
                    ("Produktseite", .products, #"\b(?:products|produkte|features|funktionen)\b"#),
                    ("Blog", .blog, #"\b(?:blog|magazin)\b"#),
                    ("Pressebereich", .press, #"\b(?:newsroom|press room|presse)\b"#),
                    ("Partnerprogramm", .partners, #"\b(?:partner program|partnerprogramm|partner werden|become a partner)\b"#),
                    ("Affiliate-Programm", nil, #"\b(?:affiliate program|affiliate-program|affiliate-programm|affiliates)\b"#),
                    ("Referral-Programm", nil, #"\b(?:refer.a.friend|referral program|refer-a-friend|freunde werben)\b"#),
                    ("Creator-Programm", nil, #"\b(?:creator program|creator-program|ambassador program|brand ambassador)\b"#),
                    ("Newsletter", nil, #"\b(?:newsletter|mailing list)\b"#)
                ]
                let financialDocument = capture(#"\b(?:annual report|annual-report|jahresabschluss|geschäftsbericht|10-k|10-q|financial statements|investor relations)\b"#,
                                                 in: text, group: 0) != nil
                if financialDocument, link.label.count > 2 && link.label.count < 150 {
                    output.finances.append(row("Finanzierung", "Veröffentlichte Finanzunterlage", link.label.cleaned,
                                               source: page.source, link: link.url, confidence: .probable))
                }
                guard let label = labels.first(where: {
                    ($0.1 != nil && $0.1 == pageRole(link.url) && companyHost(link.url) == companyHost(home.http.url))
                    || (capture($0.2, in: text, group: 0) != nil && link.url != page.http.url)
                })?.0 else { continue }
                let description = link.label.cleaned.isEmpty || link.label.count > 120 ? link.url.absoluteString : link.label.cleaned
                let evidence = row("Öffentliche Kanäle", label, description, source: page.source, link: link.url)
                if ["Preisseite", "Produktseite", "Partnerprogramm", "Affiliate-Programm"].contains(label) { output.business.append(evidence) }
                if !["Preisseite", "Produktseite"].contains(label) { output.marketing.append(evidence) }
            }
            for block in blocks where (25...420).contains(block.text.count) {
                if capture(#"\b(?:series [a-e]|seed (?:round|funding)|finanzierungsrunde|venture capital|accelerator|incubator|inkubator|förderprogramm|annual report|jahresabschluss|acquired|übernahme)\b"#,
                           in: block.text, group: 0) != nil && ([.press, .about].contains(role) || page.http.url.path().contains("investor")) {
                    output.finances.append(row("Finanzierung", "Unternehmensmeldung", block.text, source: page.source, confidence: .probable))
                }
            }
        }
        output.competitors = competitors(research, pages: site.pages, company: companyName)
        output.offers = dedupOffers(output.offers)
        output.business = dedupRows(output.business, limit: 90)
        output.marketing = dedupRows(output.marketing, limit: 45)
        output.finances = dedupRows(output.finances, limit: 38)
        output.relations = dedupRows(output.relations, limit: 40)
        return output
    }

    static func marketing(_ current: [Finding], tech: [Finding], footprint: [Finding]) -> [Finding] {
        let newsletters = ["mailchimp", "convertkit", "kit", "brevo", "sendinblue", "mailerlite", "activecampaign", "klaviyo", "omnisend"]
        let crm = ["hubspot", "salesforce", "pipedrive", "zoho crm", "intercom"]
        let affiliate = ["awin", "impact", "impact radius", "partnerstack", "rakuten advertising", "rewardful", "firstpromoter"]
        let pixels = ["facebook pixel", "meta pixel", "tiktok pixel", "linkedin insight tag", "pinterest tag",
                      "google ads", "google ads conversion tracking", "microsoft advertising", "snap pixel"]
        let tools = tech.compactMap { item -> Finding? in
            guard let details = item.technology, let source = item.source else { return nil }
            let name = item.title.lowercased()
            let title: String
            if newsletters.contains(name) { title = "Newsletter / E-Mail-Marketing" }
            else if crm.contains(name) { title = "CRM / Marketing-Automation" }
            else if affiliate.contains(name) { title = "Affiliate-Infrastruktur" }
            else if pixels.contains(name) { title = "Werbepixel / Conversion-Tracking" }
            else if details.categories.contains(.analytics) { title = "Analytics / Tracking" }
            else if details.categories.contains(.marketing) { title = "Marketing-Integration" }
            else { return nil }
            return Finding(group: "Erkannte Tools", title: title, value: item.title, source: source,
                           confidence: item.confidence, detail: "Öffentliches Technologiesignal", link: item.link, origin: .observed)
        }
        let channels = footprint.compactMap { item -> Finding? in
            guard let link = item.link, let source = item.source, item.confidence != .unavailable,
                  !["Archive", "Stellenanzeigen"].contains(item.group), item.title != "Wayback Machine" else { return nil }
            return Finding(group: item.group == "App-Bewertungen" ? item.group : "Öffentliche Kanäle",
                           title: item.title, value: item.value, source: source,
                           confidence: item.confidence, detail: item.detail, link: link,
                           origin: item.group == "Website-Verweise" ? .firstParty : .external)
        }
        return dedupRows(current + channels + tools, limit: 80)
    }

    private static func competitors(_ research: [Finding], pages: [HTMLPage], company: String?) -> [Finding] {
        guard let company else { return [] }
        let brand = company.components(separatedBy: " · Inh. ").first ?? company
        let patterns = [
            #"\b(?:competitor(?:s)?(?: is| are| include)?|Wettbewerber(?: ist| sind)?|Konkurrent(?:en)?(?: ist| sind)?|competes with)[:\s]+([\p{Lu}][\p{L}\p{N}.+&-]*(?:\s+[\p{Lu}][\p{L}\p{N}.+&-]*){0,2})"#,
            #"\b(?:alternative to|alternativen? zu|vergleich mit)[:\s]+([\p{Lu}][\p{L}\p{N}.+&-]*(?:\s+[\p{Lu}][\p{L}\p{N}.+&-]*){0,2})"#
        ].compactMap { try? NSRegularExpression(pattern: $0) }
        var result: [Finding] = []
        for article in research where article.group == "Unabhängige Pressequellen" && article.confidence != .unavailable {
            guard let source = article.source else { continue }
            for sentence in [article.title, article.value] where PeopleAnalyzer.exact(brand, in: sentence) {
                for (index, regex) in patterns.enumerated() {
                    guard let match = regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
                          let part = Range(match.range(at: 1), in: sentence) else { continue }
                    let name = String(sentence[part])
                    guard organizationName(name) != organizationName(brand) else { continue }
                    result.append(Finding(group: "Wettbewerbsumfeld", title: index == 0 ? "Als Wettbewerber genannt" : "Als Alternative genannt",
                                          value: name, source: source, confidence: .probable, detail: sentence, link: article.link, origin: .external))
                }
            }
        }
        for page in pages where !pageRole(page.http.url).legal {
            for link in page.contentLinks where companyHost(link.url) == companyHost(page.http.url) {
                let label = link.label.cleaned
                guard label.count < 150, PeopleAnalyzer.exact(brand, in: label),
                      label.range(of: #"\b(?:vs\.?|versus|alternatives?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
                result.append(Finding(group: "Wettbewerbsumfeld", title: "Unternehmenseigener Vergleich", value: label,
                                      source: page.source, confidence: .probable, link: link.url, origin: .firstParty))
            }
        }
        return dedupRows(result, limit: 25)
    }

    private static func parseOffers(_ offer: [String: Any], name: String, page: HTMLPage, link: URL?) -> [PublicOffer] {
        let specifications = schemaObjects(offer["priceSpecification"])
        let rows = specifications.isEmpty ? [offer] : specifications
        return rows.prefix(6).compactMap { row in
            guard let amount = decimal(row["price"] ?? row["lowPrice"]), amount >= 0 else { return nil }
            let currency = (row["priceCurrency"] ?? offer["priceCurrency"]) as? String
            if let currency, currency.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) == nil { return nil }
            let maximum = decimal(row["highPrice"])
            let interval = schemaLabel(row["billingDuration"] ?? row["billingIncrement"] ?? row["unitText"])
            let market = schemaLabel(offer["eligibleRegion"])
            let target = (offer["url"] as? String).flatMap(page.resolve) ?? link
            return PublicOffer(name: name, amount: amount, upperAmount: maximum.flatMap { $0 >= amount ? $0 : nil },
                               currency: currency, billing: interval, market: market, source: page.source, link: target)
        }
    }

    private static func pricingCards(_ page: HTMLPage) -> [PublicOffer] {
        let regex = try! NSRegularExpression(pattern: numericPrice)
        var heading: String?
        var rows: [PublicOffer] = []
        for block in (page.pricingBlocks.isEmpty ? page.contentBlocks : page.pricingBlocks).prefix(250) {
            let text = block.text
            if ["h2", "h3", "h4", "h5"].contains(block.tag) {
                heading = text.count <= 65 ? text : nil
                continue
            }
            guard let heading, (2...100).contains(text.count), !text.contains("%"),
                  regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) == 1,
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { continue }
            func group(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
            guard let raw = group(2) ?? group(3), let amount = decimal(raw),
                  let symbol = group(1) ?? group(4) else { continue }
            guard let matchRange = Range(match.range, in: text) else { continue }
            let lead = String(text[..<matchRange.lowerBound]).cleaned.lowercased()
            let tail = String(text[matchRange.upperBound...]).cleaned
            guard ["", "ab", "from", "starting at"].contains(lead), tail.count <= 40 else { continue }
            let cadence = capture(period, in: tail, group: 0)
            guard cadence != nil || tail.isEmpty else { continue }
            let currency = ["€": "EUR", "£": "GBP"][symbol] ?? (symbol == "$" ? nil : symbol)
            let interval = cadence.map { raw in
                let value = raw.lowercased()
                if value.contains("month") || value.contains("monat") || value == "/mo" { return "P1M" }
                if value.contains("year") || value.contains("annual") || value.contains("jähr") || value.contains("jahr") || value == "/yr" { return "P1Y" }
                if value.contains("einmalig") || value.contains("time") { return "once" }
                return raw
            }
            guard currency != nil else { continue }
            rows.append(PublicOffer(name: heading, amount: amount, currency: currency, billing: interval,
                                    market: nil, source: page.source, link: page.http.url))
        }
        return rows
    }

    private static func decimal(_ value: Any?) -> Decimal? {
        let text = (value as? String) ?? (value as? NSNumber)?.stringValue
        guard let text, text.range(of: #"^\d{1,15}(?:[.,]\d{1,6})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: text.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func dedupOffers(_ offers: [PublicOffer]) -> [PublicOffer] {
        let bounded = Array(offers.prefix(160))
        func plan(_ offer: PublicOffer) -> String { offer.name.cleaned.lowercased() }
        var seen: Set<String> = []
        return bounded.filter { offer in
            guard seen.insert(offer.id).inserted else { return false }
            guard offer.billing == nil else { return true }
            // A card can supply a billing interval omitted by the JSON-LD for the same price and offer.
            let name = plan(offer)
            return !bounded.contains { candidate in
                guard candidate.billing != nil, candidate.amount == offer.amount, candidate.currency == offer.currency,
                      candidate.market == offer.market, candidate.upperAmount == offer.upperAmount else { return false }
                let candidateName = plan(candidate)
                return name == candidateName || (candidate.source.url == offer.source.url
                    && (name.hasSuffix(" " + candidateName) || candidateName.hasSuffix(" " + name)))
            }
        }.prefix(50).map { $0 }
    }

    private static func dedupRows(_ rows: [Finding], limit: Int) -> [Finding] {
        var seen: Set<String> = []
        return rows.filter {
            let link = $0.link.map { url -> String in
                var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
                parts?.query = nil
                parts?.fragment = nil
                return parts?.string ?? url.absoluteString
            }
            return seen.insert([$0.title, $0.value.lowercased(), link ?? ""].joined(separator: "|")).inserted
        }.prefix(limit).map { $0 }
    }
}
