import Foundation

enum ContactAnalyzer {
    private static let emailPattern = #"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#
    private static let functions: [(String, [String])] = [
        ("Presse", ["press", "presse", "media", "pr", "newsroom"]),
        ("Partnerships & Affiliate", ["partner", "partnerships", "partnership", "affiliate", "kooperation"]),
        ("Vertrieb", ["sales", "vertrieb", "enterprise", "demo"]),
        ("Recruiting", ["jobs", "careers", "recruiting", "karriere", "bewerbung", "talent", "hr"]),
        ("Support", ["support", "help", "hilfe", "service", "kundenservice"])
    ]
    private static let publicMailboxes = ["hello", "info", "contact", "kontakt", "office", "team", "hallo", "mail", "enquiries"]

    static func analyze(_ pages: [HTMLPage], people: [ProfessionalProfile], name: String?) -> [BusinessContact] {
        guard let home = pages.first else { return [] }
        var result: [BusinessContact] = []
        func add(_ raw: String, kind: BusinessContact.Kind, context: String, page: HTMLPage, person: ProfessionalProfile? = nil) {
            let value: String
            let purpose = function(context)
            switch kind {
            case .email:
                let email = raw.cleaned.lowercased()
                guard capture("^(" + emailPattern + ")$", in: email) != nil,
                      let mailbox = email.split(separator: "@").first, let domain = email.split(separator: "@").last,
                      let host = companyHost(home.http.url),
                      domain == host || host.hasSuffix("." + domain) || domain.hasSuffix("." + host)
                        || ((publicMailboxes.contains(String(mailbox)) || function(String(mailbox)) != nil)
                            && (purpose != nil || [.contact, .imprint, .press].contains(pageRole(page.http.url)))) else { return }
                value = email
            case .phone:
                let phone = raw.cleaned
                let international = phone.hasPrefix("+") || phone.hasPrefix("00")
                let dialable = international ? phone.replacingOccurrences(of: "(0)", with: "") : phone
                let digits = dialable.filter(\.isNumber)
                guard (7...16).contains(digits.count), phone.range(of: #"^\+?[0-9][0-9 ()/\-.]{5,32}$"#, options: .regularExpression) != nil else { return }
                let normalized = international && !phone.hasPrefix("+") ? String(digits.dropFirst(2)) : digits
                value = (international ? "+" : "") + normalized
            case .form: value = page.http.url.absoluteString
            }
            result.append(BusinessContact(kind: kind, value: value,
                                          function: purpose ?? function(value.components(separatedBy: "@").first ?? "") ?? "Allgemein",
                                          source: page.source, personID: person?.id))
        }

        for page in pages where ![.privacy, .terms].contains(pageRole(page.http.url)) {
            let role = pageRole(page.http.url)
            let pathContext = page.http.url.path()
            let contactPage = [.contact, .press, .imprint, .partners].contains(role) || function(pathContext) != nil
            let objects = Array(page.jsonLD.prefix(650))
            for object in objects where PeopleAnalyzer.belongs(object, to: home, page: page, name: name) {
                for contact in [object] + schemaObjects(object["contactPoint"]) {
                    let context = (contact["contactType"] as? String ?? "") + " " + pathContext
                    for mail in schemaStrings(contact["email"]) { add(stripScheme(mail, scheme: "mailto"), kind: .email, context: context, page: page) }
                    for phone in schemaStrings(contact["telephone"]) { add(stripScheme(phone, scheme: "tel"), kind: .phone, context: context, page: page) }
                }
            }
            for object in objects where schemaTypes(object).contains("Person") {
                guard let name = schemaLabel(object), let person = linkedPerson(name, page: page, people: people) else { continue }
                if let mail = object["email"] as? String { add(stripScheme(mail, scheme: "mailto"), kind: .email, context: pathContext, page: page, person: person) }
                if contactPage, let phone = object["telephone"] as? String {
                    add(stripScheme(phone, scheme: "tel"), kind: .phone, context: pathContext, page: page, person: person)
                }
            }
            for anchor in page.all("a").prefix(800) {
                guard let href = anchor["href"] else { continue }
                let context = anchor.text + " " + pathContext
                let person = people.first { PeopleAnalyzer.exact($0.name, in: anchor.text) }
                    .flatMap { linkedPerson($0.name, page: page, people: people) }
                if href.lowercased().hasPrefix("mailto:"), contactPage || anchor.isContent || function(context) != nil {
                    add(stripScheme(href, scheme: "mailto"), kind: .email, context: context, page: page, person: person)
                }
                if href.lowercased().hasPrefix("tel:"), contactPage || function(context) != nil {
                    add(stripScheme(href, scheme: "tel"), kind: .phone, context: context, page: page, person: person)
                }
            }
            guard contactPage else { continue }
            for line in page.paragraphs.prefix(300) where line.count < 310 {
                let person = people.first { PeopleAnalyzer.exact($0.name, in: line) }
                    .flatMap { linkedPerson($0.name, page: page, people: people) }
                if let mail = capture("(" + emailPattern + ")", in: line) {
                    add(mail, kind: .email, context: line + " " + pathContext, page: page, person: person)
                }
                if let phone = capture(#"\b(?:Telefon|Tel\.?|Phone|Call|Rufnummer)[:\s]+(\+?[0-9][0-9 ()/\-]{6,23})"#, in: line) {
                    add(phone, kind: .phone, context: line + " " + pathContext, page: page, person: person)
                }
            }
            guard role == .contact || (contactPage && role != .imprint),
                  page.all("form").contains(where: {
                      let route = [$0["id"], $0["name"], $0["class"], $0["action"]].compactMap { $0 }.joined(separator: " ").lowercased()
                      return ["contact", "kontakt", "sales", "support", "enquiry"].contains(where: route.contains)
                        || (role == .contact && !page.all("textarea").isEmpty)
                  }),
                  page.all("input").contains(where: { $0["type"]?.lowercased() == "email" }) || !page.all("textarea").isEmpty
            else { continue }
            add("", kind: .form, context: pathContext, page: page)
        }
        let classified = Set(result.filter { $0.function != "Allgemein" }.map { $0.kind.rawValue + "|" + $0.value })
        let groups = Dictionary(grouping: result.filter {
            $0.function != "Allgemein" || !classified.contains($0.kind.rawValue + "|" + $0.value)
        }, by: \.id)
        return groups.values.compactMap { items -> BusinessContact? in
            guard var contact = items.first else { return nil }
            let ids = Set(items.compactMap(\.personID))
            contact.personID = ids.count == 1 ? ids.first : nil
            var seen: Set<URL> = [contact.source.url]
            contact.alternateSources = items.map(\.source).filter { seen.insert($0.url).inserted }
            return contact
        }.sorted { ($0.function, $0.kind.rawValue, $0.value) < ($1.function, $1.kind.rawValue, $1.value) }
            .prefix(60).map { $0 }
    }

    private static func linkedPerson(_ name: String, page: HTMLPage, people: [ProfessionalProfile]) -> ProfessionalProfile? {
        let matches = people.filter { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            && $0.roles.contains(where: { $0.source?.url == page.http.url }) }
        return matches.count == 1 ? matches.first : nil
    }

    private static func stripScheme(_ value: String, scheme: String) -> String {
        guard value.lowercased().hasPrefix(scheme + ":") else { return value }
        let part = String(value.dropFirst(scheme.count + 1).prefix { $0 != "?" && $0 != ";" })
        return part.removingPercentEncoding ?? part
    }

    private static func function(_ context: String) -> String? {
        let words = Set(context.lowercased().components(separatedBy: CharacterSet.letters.inverted))
        return functions.first { entry in entry.1.contains(where: words.contains) }?.0
    }
}
