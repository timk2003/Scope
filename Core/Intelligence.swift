import Foundation

enum EvidenceOrigin: String, Codable, Sendable {
    case firstParty = "Unternehmensangabe"
    case external = "Externe Quelle"
    case observed = "Direkt beobachtet"
    case inferred = "Aus Belegen abgeleitet"
}

struct Intelligence: Codable, Sendable {
    var people: [ProfessionalProfile] = []
    var contacts: [BusinessContact] = []
    var business: [Finding] = []
    var offers: [PublicOffer] = []
    var finances: [Finding] = []
    var relations: [Finding] = []
    var marketing: [Finding] = []
    var competitors: [Finding] = []
    var platforms: [Finding] = []

    var groups: [(String, [Finding])] {
        [("Personen", people.flatMap { person in
            person.evidence.map { item in
                Finding(group: person.name, title: item.title, value: item.value, source: item.source,
                        confidence: item.confidence, detail: item.detail, link: item.link, origin: item.origin)
            }
        }), ("Kontakte", contacts.map(\.finding)),
         ("Geschäftsprofil", business + offers.map(\.finding)), ("Finanzen", finances),
         ("Unternehmensbeziehungen", relations), ("Marketing", marketing), ("Wettbewerbsumfeld", competitors),
         ("Plattformdetails", platforms)]
    }
}

struct ProfessionalProfile: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    var evidence: [Finding]
    var photoURL: URL?
    var photo: Data?
    var photoSource: Source?

    var roles: [Finding] { evidence.filter { ["Position", "Rolle"].contains($0.title) } }
    var linkedIn: URL? { evidence.first(where: { $0.title == "LinkedIn" })?.link }
}

struct BusinessContact: Codable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case email = "E-Mail"
        case phone = "Telefon"
        case form = "Kontaktformular"
    }

    let kind: Kind
    let value: String
    let function: String
    let source: Source
    var personID: String?
    var alternateSources: [Source] = []

    var id: String { kind.rawValue + "|" + value.lowercased() + "|" + function }
    var link: URL? {
        switch kind {
        case .email:
            var parts = URLComponents()
            parts.scheme = "mailto"
            parts.path = value
            return parts.url
        case .phone:
            return URL(string: "tel:" + value.filter { $0.isASCII && ($0.isNumber || $0 == "+") })
        case .form: return source.url
        }
    }

    var finding: Finding {
        Finding(group: function, title: kind.rawValue, value: value, source: source, link: link, origin: .firstParty)
    }
}

struct PublicOffer: Codable, Identifiable, Sendable {
    let name: String
    let amount: Decimal
    var upperAmount: Decimal?
    let currency: String?
    let billing: String?
    let market: String?
    let source: Source
    var link: URL?

    var id: String {
        [key, NSDecimalNumber(decimal: amount).stringValue,
         upperAmount.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""].joined(separator: "|")
    }
    var key: String {
        [name, currency ?? "", billing ?? "", market ?? ""].map { $0.cleaned.lowercased() }.joined(separator: "|")
    }

    var displayPrice: String {
        let start = NSDecimalNumber(decimal: amount).stringValue
        let price = upperAmount.map { start + " – " + NSDecimalNumber(decimal: $0).stringValue } ?? start
        let cadence = billing.map { code in
            switch code {
            case "P1M": L10n.text("Pro Monat")
            case "P1Y": L10n.text("Pro Jahr")
            case "once": L10n.text("Einmalig")
            default: code
            }
        }
        return [price, currency, cadence, market].compactMap { $0 }.joined(separator: " · ")
    }

    var finding: Finding {
        Finding(group: "Öffentliche Preise", title: name, value: displayPrice, source: source, link: link, origin: .firstParty)
    }
}

func schemaTypes(_ object: [String: Any]) -> [String] {
    ((object["@type"] as? [String]) ?? (object["@type"] as? String).map { [$0] } ?? [])
        .map { $0.split(separator: "/").last.map(String.init) ?? $0 }
}

func schemaObjects(_ value: Any?) -> [[String: Any]] {
    (value as? [[String: Any]]) ?? (value as? [String: Any]).map { [$0] } ?? []
}

func schemaStrings(_ value: Any?) -> [String] {
    (value as? [String]) ?? (value as? String).map { [$0] } ?? []
}

func schemaLabel(_ value: Any?) -> String? {
    (value as? String ?? (value as? [String: Any])?["name"] as? String)?.cleaned
}

func companyHost(_ url: URL) -> String? {
    url.host()?.lowercased().replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
}

func uniqueFindings(_ findings: [Finding]) -> [Finding] {
    var seen: Set<String> = []
    return findings.filter { row in
        let key = [row.group, row.title, row.value, row.source?.url.absoluteString, row.link?.absoluteString]
            .compactMap { $0?.folding(options: [.caseInsensitive], locale: nil) }.joined(separator: "\n")
        return seen.insert(key).inserted
    }
}
