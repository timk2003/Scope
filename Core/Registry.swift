import Foundation

enum RegistryAnalyzer {
    private struct Result: Decodable {
        struct Record: Decodable {
            struct Attributes: Decodable {
                struct Entity: Decodable {
                    struct Name: Decodable { let name: String }
                    struct Address: Decodable {
                        let addressLines: [String]?
                        let city: String?
                        let postalCode: String?
                        let country: String?
                    }
                    struct Authority: Decodable { let id: String? }
                    let legalName: Name
                    let legalAddress: Address?
                    let headquartersAddress: Address?
                    let registeredAs: String?
                    let registeredAt: Authority?
                    let creationDate: String?
                    let status: String?
                }

                struct Registration: Decodable { let status: String?; let validationSources: String? }
                let lei: String
                let entity: Entity
                let registration: Registration?
            }
            let attributes: Attributes
        }
        let data: [Record]
    }

    static func analyze(_ facts: [Finding], home: HTMLPage, http: HTTP) async -> [Finding] {
        let group = "LEI-Register"
        let name = facts.first { $0.title == "Unternehmensname" && [.confirmed, .probable].contains($0.confidence) }?.value
            ?? home.meta("og:site_name") ?? registrableHint(home.http.url.host() ?? "")
        let applicant = capture(#"^(.+?)[\s,·–—-]+Inh\."#, in: name) ?? name
        guard (3...180).contains(applicant.count) else { return [] }
        let search = endpoint("https://api.gleif.org/api/v1/lei-records", [
            "filter[entity.legalName]": applicant, "page[size]": "12"
        ])
        var source = Source(name: "GLEIF · LEI-Daten", url: search)
        do {
            let response = try await http.fetch(search, maxBytes: 375_000, timeout: 7)
            source.retrievedAt = response.date
            let rows = try response.json(Result.self).data.map(\.attributes)
            let exact = rows.filter { canonical($0.entity.legalName.name) == canonical(applicant) }
            let registerID = facts.first { $0.title == "Handelsregisternummer" }?.value
            let city = facts.first { $0.title == "Unternehmenssitz" }?.value
            let matching = exact.filter { row in
                if let registerID, let registry = row.entity.registeredAs, !registry.isEmpty {
                    return canonical(registry) == canonical(registerID)
                }
                if let city, let registeredCity = row.entity.legalAddress?.city {
                    return canonical(city) == canonical(registeredCity)
                }
                return false
            }
            guard let record = matching.count == 1 ? matching.first : (matching.isEmpty && exact.count == 1 ? exact.first : nil) else {
                return [unavailable(group, "GLEIF", exact.isEmpty ? "Kein Eintrag mit übereinstimmendem Namen" : "Namensgleiche Einträge ohne eindeutige Zuordnung", source: source)]
            }
            let authority = record.entity.registeredAt?.id
            let confidence: Confidence = matching.count == 1 ? .confirmed : .probable
            let link = URL(string: "https://api.gleif.org/api/v1/lei-records/")!.appending(path: record.lei)
            source = Source(name: "GLEIF · LEI-Datensatz", url: link, retrievedAt: response.date)
            let address = record.entity.legalAddress
            let components = (address?.addressLines ?? []) + [
                [address?.postalCode, address?.city].compactMap { $0 }.joined(separator: " "), address?.country ?? ""
            ]
            let year = record.entity.creationDate.flatMap { capture(#"^(\d{4})"#, in: $0) }
            let values: [(String, String?)] = [
                ("Legal Entity Identifier", record.lei), ("Unternehmensname", record.entity.legalName.name),
                ("Anschrift", components.filter { !$0.isEmpty }.joined(separator: ", ")),
                ("Unternehmenssitz", record.entity.headquartersAddress?.city),
                ("Gründungsjahr", year), ("Registrierungskennung", record.entity.registeredAs),
                ("Registerbehörden-Code", authority), ("Rechtsträgerstatus", record.entity.status),
                ("LEI-Status", record.registration?.status)
            ]
            return values.compactMap { title, value in
                guard let value, !value.isEmpty else { return nil }
                return Finding(group: group, title: title, value: value, source: source, confidence: confidence,
                               detail: [matching.isEmpty ? "Zuordnung über übereinstimmenden Namen" : "Name und Registerkennung oder Ort stimmen überein",
                                        record.registration?.validationSources].compactMap { $0 }.joined(separator: " · "))
            }
        } catch { return [unavailable(group, "GLEIF", error.localizedDescription, source: source)] }
    }

    private static func canonical(_ input: String) -> String {
        input.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}
