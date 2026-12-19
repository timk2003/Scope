import Foundation

enum L10n {
    static func text(_ key: String, bundle: Bundle = .main) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func format(_ key: String, _ arguments: String...) -> String {
        String(format: text(key), arguments: arguments)
    }

    // Stored reports use stable field names and text. Translate generated labels at presentation
    // time so a language change also works for reports saved by earlier versions.
    private static let templates: [(key: String, pattern: NSRegularExpression)] = [
        "Die Quelle antwortete mit HTTP %@.", "Explizite Selbstbeschreibung · %@",
        "Recherche im öffentlichen Register öffnen · %@", "Organisation im Abschnitt „%@“",
        "DNS-Status %@", "%@ · Präfix unbekannt", "Umsatz · %@",
        "%@ relevante Regeln · %@ Sitemap-Verweise", "%@ Einträge",
        "%@ HTML-Seiten · %@ geprüfte interne URLs", "Seite · %@", "%@ Eigenschaften",
        "%@ Skripte vorhanden", "%@ Angaben", "%@ auf %@", "%@ Bilder auf %@", "%@ Bilder · %@ ohne Attribut · %@ leer",
        "%@ Bytes · begrenzt", "%@ Bytes", "%@ Wörter", "%@ Vorkommen · %@ Seiten",
        "Abhängigkeit von %@", "Ressourcenversion · %@", "WebKit-Abruf fehlgeschlagen: %@", "JavaScript-Global %@",
        "Abgeleitet · %@", "Erkannt · %@", "Angekündigt über Alt-Svc · %@", "Tatsächlich ausgehandelt · %@"
    ].map { key in
        let expression = key.components(separatedBy: "%@").map(NSRegularExpression.escapedPattern)
            .joined(separator: "(.+?)")
        return (key, try! NSRegularExpression(pattern: "\\A" + expression + "\\z"))
    }

    static func finding(_ value: String, bundle: Bundle = .main) -> String {
        let translated = text(value, bundle: bundle)
        guard value == translated, value.utf8.count <= 1024 else { return translated }
        let range = NSRange(value.startIndex..., in: value)
        for template in templates {
            let format = text(template.key, bundle: bundle)
            guard format != template.key, let match = template.pattern.firstMatch(in: value, range: range) else { continue }
            let arguments = (1..<match.numberOfRanges).compactMap { index in
                Range(match.range(at: index), in: value).map { String(value[$0]) }
            }
            return String(format: format, arguments: arguments)
        }
        return value
    }
}

extension Finding {
    var displayGroup: String { L10n.finding(group) }

    var displayTitle: String {
        if technology != nil || group.hasPrefix("Extrahierte Keywords · ")
            || group.hasPrefix("Wortkombinationen · ") || group.hasPrefix("Thematische Schwerpunkte · ") {
            return title
        }
        return L10n.finding(title)
    }

    var displayValue: String {
        if origin != nil, title == "Rolle" { return L10n.text(value) }
        let seoMetrics = ["Open Graph", "JSON-LD", "Hreflang", "Bild-Alt-Texte", "HTML-Größe", "Textumfang"]
        if confidence == .unavailable || technology != nil || group == "Crawl"
            || group == "Transport" || group == "Security-Header" || group == "Cookies"
            || (group == "Zertifikat" && title == "Systemvertrauen")
            || (title == "Rechtsform" && value == "Einzelunternehmen")
            || (title == "Finanzinformationen" && value.hasPrefix("Umsatz · "))
            || (group == "Offene Daten" && value == "Eintrag mit passender offizieller Website")
            || (group == "Unabhängige Pressequellen" && value == "Unternehmensname in der veröffentlichten Überschrift")
            || (group == "Archive" && value == "Snapshot verfügbar")
            || (group.hasPrefix("Seite · ") && seoMetrics.contains(title))
            || (group == "SEO-Hinweise" && ["Mehrere H1", "Alt-Attribute fehlen"].contains(title))
            || group.hasPrefix("Extrahierte Keywords · ") || group.hasPrefix("Wortkombinationen · ")
            || group.hasPrefix("Thematische Schwerpunkte · ") {
            return L10n.finding(value)
        }
        return value
    }

    var displayDetail: String? {
        if let technology {
            return technology.evidence.map { evidence in
                let version = evidence.version.map { " · Version " + $0 } ?? ""
                return "\(L10n.finding(evidence.method))\(version) · \(evidence.displaySample)\n\(evidence.source.url.absoluteString)"
            }.joined(separator: "\n\n")
        }
        if title == "Bild-Alt-Texte", let detail {
            return detail.components(separatedBy: "\n").map { line in
                let fields = line.components(separatedBy: "  ·  ")
                guard fields.count == 2, fields[1] == "Alt-Attribut fehlt" else { return line }
                return L10n.text(fields[0]) + "  ·  " + L10n.text(fields[1])
            }.joined(separator: "\n")
        }
        return detail.map { L10n.finding($0) }
    }
}

extension TechnologyEvidence {
    var displaySample: String { method == "Abgeleitete Erkennung" ? L10n.finding(sample) : sample }
}
