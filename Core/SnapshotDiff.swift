import Foundation

enum SnapshotDiff {
    struct Change: Identifiable {
        let group: String
        let title: String
        let before: [Finding]
        let after: [Finding]
        var id: String { group + "|" + title }

        var kind: String {
            if before.isEmpty { return "Neu beobachtet" }
            if after.isEmpty { return "Nicht erneut beobachtet" }
            return "Geändert"
        }
    }

    private struct Key: Hashable {
        let group: String
        let title: String
    }

    static func sameSite(_ a: Report, _ b: Report) -> Bool {
        guard let host = companyHost(a.finalURL) else { return false }
        return host == companyHost(b.finalURL)
    }

    static func compare(_ before: Report, _ after: Report) -> [Change] {
        let includeExpansion = before.intelligence != nil && after.intelligence != nil
        let old = observations(before, includeExpansion: includeExpansion)
        let new = observations(after, includeExpansion: includeExpansion)
        return Set(old.keys).union(new.keys).sorted { ($0.group, $0.title) < ($1.group, $1.title) }.compactMap { key in
            let a = old[key, default: []]
            let b = new[key, default: []]
            guard Set(a.map(\.value)) != Set(b.map(\.value)) else { return nil }
            return Change(group: key.group, title: key.title, before: a, after: b)
        }
    }

    private static func observations(_ report: Report, includeExpansion: Bool) -> [Key: [Finding]] {
        var result: [Key: [Finding]] = [:]
        func add(_ row: Finding, group: String, title: String? = nil, value: String? = nil) {
            guard row.confidence != .unavailable else { return }
            var item = row
            if let value {
                item = Finding(group: group, title: title ?? row.title, value: value, source: row.source,
                               confidence: row.confidence, detail: row.detail, link: row.link, origin: row.origin)
            }
            result[Key(group: group, title: title ?? row.title), default: []].append(item)
        }

        for row in report.findings(.technology) {
            guard let tech = row.technology else { continue }
            let state = row.title == "HTTP/3" ? row.value.components(separatedBy: " · ").first : nil
            let value = tech.versions.isEmpty ? (state ?? "Erkannt") : tech.versions.sorted().joined(separator: " / ")
            add(row, group: "Technologien", value: value)
        }
        let companyFields = Set(["Unternehmensname", "Rechtsform", "Geschäftsführung", "Gründer", "Unternehmenssitz",
                                 "Anschrift", "Handelsregisternummer", "Branche", "Partnerschaften"])
        for row in report.findings(.company) where companyFields.contains(row.title)
            && row.detail != "Thematisch passender Textbeleg" {
            add(row, group: "Unternehmen")
        }
        for row in report.findings(.seo) where ["Seitentitel", "Meta-Description", "Canonical"].contains(row.title) {
            add(row, group: "SEO & Keywords", title: row.title + " · " + (row.source?.url.path() ?? "/"))
        }
        for row in report.findings(.research) where row.group == "Unabhängige Pressequellen" {
            if let link = row.link { add(row, group: "Presse", title: row.title, value: link.absoluteString) }
        }
        if includeExpansion, let extra = report.intelligence {
            for person in extra.people {
                for role in person.roles { add(role, group: "Personen", title: person.name) }
            }
            for offer in extra.offers {
                let identity = [offer.name, offer.currency, offer.billing, offer.market].compactMap { $0 }.joined(separator: " · ")
                add(offer.finding, group: "Öffentliche Preise", title: identity)
            }
            for row in extra.business where row.title == "Produkt oder Dienstleistung" || row.title == "Produktseite" {
                add(row, group: "Produkte & Dienstleistungen", title: row.value, value: row.link?.path() ?? row.value)
            }
            for row in extra.relations {
                add(row, group: "Unternehmensbeziehungen", title: row.title + " · " + row.value,
                    value: row.link?.absoluteString ?? row.value)
            }
        }
        return result
    }
}
