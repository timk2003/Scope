import CoreGraphics
import Foundation
import SwiftData

@main
struct Verify {
    static func main() async throws {
        let file = URL(fileURLWithPath: "Resources/fingerprints.json")
        let fingerprints = try JSONDecoder().decode([Fingerprint].self, from: Data(contentsOf: file))
        print("Fingerprints: \(fingerprints.count)")
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.count == 2, arguments[0] == "--fellakte-build" {
            try await fellAkteBuild(arguments[1], fingerprints: fingerprints)
            return
        }
        if arguments.isEmpty || arguments == ["--self-test"] {
            try await selfTest(fingerprints)
            return
        }
        let addresses = arguments.filter { !["--webkit", "--technologies", "--intelligence"].contains($0) }
        var engine = Engine(fingerprints: fingerprints)
        if arguments.contains("--webkit") {
            engine.browser = { url, robots, rules in
                await BrowserTechnologyScan(url: url, robots: robots, fingerprints: rules).run()
            }
        }
        var failed = false
        for input in addresses {
            do {
                let report = try await engine.analyze(webURL(input)) { area, stage in
                    print("\(input) · \(area.rawValue) · \(stage.rawValue)")
                }
                print("\(report.host) · \(report.title)")
                for area in Area.modules {
                    let rows = report.findings(area)
                    let available = rows.filter { $0.confidence != .unavailable }.count
                    print("\(area.rawValue): \(available) Befunde, \(rows.count - available) nicht verfügbar")
                }
                if arguments.contains("--intelligence"), let data = report.intelligence {
                    print("  Personen: \(data.people.count) · Kontakte: \(data.contacts.count) · Preise: \(data.offers.count)")
                    print("  Finanzbelege: \(data.finances.count) · Beziehungen: \(data.relations.count) · Wettbewerbsbelege: \(data.competitors.count)")
                    for detail in data.platforms {
                        print("  \(detail.group) · \(detail.title): \(detail.value) · \(detail.source?.url.absoluteString ?? "")")
                    }
                }
                if arguments.contains("--technologies") {
                    for finding in report.findings(.technology) {
                        let methods = Set(finding.technology?.evidence.map(\.method) ?? []).sorted().joined(separator: ", ")
                        print("  \(finding.title): \(finding.value) \(methods)")
                    }
                }
            } catch {
                failed = true
                print("\(input): \(error.localizedDescription)")
            }
        }
        if failed { exit(1) }
    }

    private static func selfTest(_ fingerprints: [Fingerprint]) async throws {
        for rule in fingerprints.flatMap(\.signals) {
            _ = try NSRegularExpression(pattern: rule.regex, options: .caseInsensitive)
        }
        let localizations = URL(fileURLWithPath: "App", isDirectory: true)
        guard let englishBundle = Bundle(url: localizations.appending(path: "en.lproj")),
              let germanBundle = Bundle(url: localizations.appending(path: "de.lproj")) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try check(L10n.text("Übersicht", bundle: englishBundle) == "Overview", "English interface labels")
        try check(L10n.text("Deep Research", bundle: germanBundle) == "Vertiefte Recherche", "Deutsche Oberflächentexte")
        try check(L10n.finding("1.021 Einträge", bundle: englishBundle) == "1.021 entries", "Saved results support localized counts")
        try check(L10n.finding("Seite · /about", bundle: englishBundle) == "Page · /about", "Localized report labels preserve the URL path")
        try check(L10n.finding("FellAkte", bundle: englishBundle) == "FellAkte", "Untranslated source text is preserved")
        try await intelligenceCases(fingerprints)
        try check(fingerprints.count >= 170, "Fingerprint-Katalog vollständig geladen")
        try check(try webURL(" fixture.example/#start ").absoluteString == "https://fixture.example/", "URL-Normalisierung")
        try check((try? webURL("file:///private")) == nil, "Nicht-Web-Schema abgewiesen")
        try check((try? webURL("https://user:pass@fixture.example")) == nil, "Zugangsdaten abgewiesen")
        let policy = Robots("""
        User-agent: *
        Disallow: /
        User-agent: Scope
        Disallow: /hidden*
        Allow: /hidden/public$
        """)
        try check(policy.allows(try webURL("https://fixture.example/ordinary")), "Spezifischer robots-Agent")
        try check(!policy.allows(try webURL("https://fixture.example/hidden?q=1")), "robots-Wildcard")
        try check(policy.allows(try webURL("https://fixture.example/hidden/public")), "Längste robots-Regel")
        try check(!policy.allows(try webURL("https://fixture.example/hidden/public?q=1")), "robots-Endanker")

        let http = HTTP(protocolClasses: [FixtureProtocol.self])
        let engine = Engine(fingerprints: fingerprints)
        let report = try await engine.analyze(webURL("fixture.example"), http: http)
        try check(report.host == "fixture.example", "Engine erhält Ziel-URL")
        try check(Area.modules.allSatisfy { !report.findings($0).isEmpty }, "Alle sieben Module liefern Ergebnisse")
        try check(report.findings(.technology).contains { $0.title == "WordPress" && $0.value.contains("6.8") }, "Fingerprint mit Version")
        try check(report.findings(.seo).contains { $0.title == "Defekter Link" && $0.value.contains("404") }, "Defekter interner Link")
        try check(!report.findings(.seo).contains { $0.source?.url.path() == "/hidden" }, "robots-Sperre im Crawl")
        try check(report.findings(.seo).contains { $0.group == "Extrahierte Keywords · Deutsch" }, "Lokale Keyword-Extraktion")
        try check(report.findings(.seo).contains { $0.title == "Hreflang" }, "Hreflang-Extraktion")
        try check(report.findings(.company).contains { $0.title == "Anschrift" && $0.value.contains("10827") }, "Impressum mit HTML-Zeilenumbrüchen")
        try check(report.findings(.company).contains { $0.title == "Umsatzsteuer-ID" && $0.value == "DE123456789" }, "Umsatzsteuer-ID")
        try check(report.findings(.company).contains { $0.title == "Legal Entity Identifier" }, "GLEIF-Datensatz zugeordnet")
        try check(report.findings(.infrastructure).contains { $0.title == "ASN" && $0.value == "AS64496" }, "ASN über öffentliches Datenschema")
        try check(report.findings(.infrastructure).contains { $0.title == "Registrierte Domain" }, "RDAP-Bootstrap und Register")
        try check(report.findings(.infrastructure).contains { $0.title == "Subdomain" && $0.value == "app.fixture.example" }, "Certificate Transparency")
        try check(report.findings(.security).contains { $0.title == "SPF" && $0.confidence == .confirmed }, "SPF")
        try check(report.findings(.security).contains { $0.title == "DMARC" && $0.confidence == .confirmed }, "DMARC")
        try check(report.findings(.security).contains {
            $0.title == "session" && $0.value.contains("SameSite=Lax") && !$0.value.contains("do-not-persist")
        }, "Cookie-Attribute ohne Cookie-Wert")
        try check(report.findings(.footprint).contains { $0.title == "GitHub" && $0.link?.host() == "github.com" }, "Website-Profil mit direkter Quelle")
        try check(report.findings(.footprint).contains { $0.title == "Wayback Machine" && $0.link != nil }, "Wayback-Quelle")
        try check(report.findings(.research).contains { $0.group == "Geschäftsmodell" && $0.confidence == .probable }, "Lokal zugeordneter Recherchebeleg")
        try check(report.findings(.research).contains { $0.group == "Unabhängige Pressequellen" && $0.source?.url.host() == "press.example" && $0.value.contains("Veranstaltung") }, "Pressesuche mit direktem Artikel")
        try check(report.findings(.research).contains { $0.group == "Offene Daten" && $0.source?.name == "Wikidata" }, "Wikidata mit Übereinstimmung der offiziellen Website")
        try check(report.findings(.research).contains { $0.title == "GitHub-Organisation" && $0.origin == .external },
                  "GitHub-Enrichment erfordert die offizielle Domain als Rückverlinkung")
        try check(report.intelligence?.finances.contains { $0.title == "Umsatz" && $0.value == "150000 EUR"
                  && $0.detail?.contains("2025") == true && $0.link?.lastPathComponent == "report.pdf" } == true,
                  "Externe Finanzkennzahl mit Währung, Bezugsjahr und Originalbeleg")
        try check(report.intelligence?.people.contains { $0.name == "Mara Beispiel" && $0.linkedIn?.path().hasSuffix("mara-beispiel") == true
                  && $0.roles.contains(where: { $0.origin == .firstParty }) && $0.roles.contains(where: { $0.origin == .external }) } == true,
                  "Personenabgleich über dokumentierte Rolle derselben Organisation")
        try check(report.intelligence?.marketing.contains { $0.group == "App-Bewertungen"
                  && $0.value.contains("4.5/5") && $0.value.contains("n=34") } == true,
                  "App-Store-Bewertung für die bereits offiziell verlinkte App")
        try check(report.siteIcon.flatMap { SiteIcon.thumbnail($0) } != nil, "Favicon über 350 KB geladen, verkleinert und gespeichert")
        try check(report.findings(.technology).contains {
            $0.title == "Tailwind CSS" && $0.value.contains("4.1.7") && $0.source?.url.path() == "/example.css"
        }, "CSS-Fingerprint mit Ressource als Quelle")
        try check(report.findings(.technology).contains { $0.title == "Geist" && $0.source?.url.path() == "/example.css" },
                  "Selbst gehostete Schrift erkannt")
        try check(report.findings(.technology).contains { $0.title == "React" && $0.source?.url.path() == "/example.js" },
                  "JavaScript-Ressource als Fingerprint-Quelle")
        let keywordRows = report.findings(.seo).filter {
            ["Extrahierte Keywords", "Wortkombinationen", "Thematische Schwerpunkte"].contains(where: $0.group.hasPrefix)
        }
        try check(keywordRows.contains { $0.group.hasSuffix("Englisch") && $0.title.contains("project") }, "Englische Alternativseite separat ausgewertet")
        try check(!keywordRows.map(\.title).joined(separator: " ").lowercased().contains("hausboot"), "Navigation und Footer von Keywords ausgeschlossen")
        try check(!keywordRows.map(\.title).joined(separator: " ").lowercased().contains("urheberrecht"), "Impressum bei Keywords ausgeschlossen")
        try check(!keywordRows.map(\.title).joined(separator: " ").lowercased().contains("protected"), "E-Mail-Platzhalter ausgeschlossen")
        try check(report.findings(.company).contains { $0.title == "Gründer" && $0.value == "Mara Beispiel" && $0.source?.url.path() == "/ueber-uns" },
                  "Explizite Gründerinnenangabe aus Unternehmensseite")
        try check(CompanyAnalyzer.founders(in: ["Tim Krisch, Gründer von FellAkte"]).first?.name == "Tim Krisch",
                  "Gründer-Satzform aus der öffentlichen FellAkte-Seite")
        try check(CompanyAnalyzer.founders(in: ["FellAkte, Inh. Tim Krisch"]).isEmpty, "Inhaber-Angabe ergibt keine Gründerrolle")
        try check(report.findings(.company).contains {
            $0.title == "Partnerschaften" && $0.value == "Pfotenhilfe Nord" && $0.link?.path() == "/partners/pfotenhilfe"
        }, "Konkreter offizieller Partner auf der priorisierten Sitemap-Seite")
        try check(report.findings(.company).contains { $0.title == "Partnerschaften" && $0.value == "Tierheim Am Park"
            && $0.link?.host() == "tierheim.example" }, "Externe Partnerkarte über Überschrift und Partnerabschnitt belegt")
        try check(!report.findings(.company).contains { $0.title == "Partnerschaften" && $0.value == "Werbeanbieter" },
                  "Affiliate-Karte wird nicht als Partnerschaft ausgegeben")
        for title in ["Instagram", "Facebook", "Apple App Store", "Google Play Store"] {
            try check(report.findings(.footprint).filter { $0.title == title }.count == 1, title + "-Varianten dedupliziert")
        }
        try check(!report.findings(.seo).contains { $0.group == "SEO-Hinweise" && $0.title.contains("Noindex") && $0.source?.url.path() == "/impressum" },
                  "Rechtliches Noindex bleibt neutral")
        try check(report.findings(.seo).contains { $0.title == "Meta robots" && $0.source?.url.path() == "/impressum" },
                  "Rohes Noindex im Seitendetail erhalten")
        try check(report.findings(.seo).contains { $0.group == "SEO-Hinweise" && $0.title.contains("Noindex") && $0.source?.url.path() == "/en" },
                  "Noindex der Inhaltsseite bleibt sichtbar")
        try check(report.findings(.research).contains { $0.group == "Unabhängige Pressequellen" && $0.title == "Artikel lesen" && $0.confidence == .unavailable },
                  "Externe robots.txt sperrt passenden Treffer")
        try check(report.findings(.research).contains { $0.group == "Unabhängige Referenzen" && $0.source?.url.host() == "de.wikipedia.org" },
                  "Wikipedia-Einleitung aus zugeordnetem Artikel")
        try technologyCases(fingerprints)
        let ownerHTTP = HTTP(protocolClasses: [FixtureProtocol.self])
        let rootHTML = try await ownerHTTP.fetch(webURL("fixture.example"))
        let pressHTML = try await ownerHTTP.fetch(webURL("fixture.example/press"))
        let ownerName = Finding(group: "Unternehmensprofil", title: "Unternehmensname", value: "Fixture Studio · Inh. Mara Beispiel",
                                source: rootHTML.source)
        let ownerResearch = await ResearchAnalyzer.external(pages: [HTMLPage(rootHTML), HTMLPage(pressHTML)], facts: [ownerName], http: ownerHTTP)
        try check(ownerResearch.research.contains {
            $0.group == "Unabhängige Pressequellen" && $0.source?.url.host() == "press.example" && $0.confidence == .probable
        }, "Pressebeleg wird auch für Firmennamen mit Inhaberzusatz zugeordnet")
        let modelFixture = Data("""
        {"data":[
          {"id":"example/free:free","name":"Free","pricing":{"prompt":"0","completion":0,"overrides":[{"utc_start":0,"prompt":"0"}]}},
          {"id":"example/paid:free","name":"Variable","pricing":{"prompt":"0","completion":"0","overrides":[{"utc_start":100,"completion":"0.001"}]}},
          {"id":"example/bad","pricing":{"prompt":"none","completion":null}},
          {"id":"example/batch","name":"Batch","endpoints":["/api/v1/batches"],"pricing":{"prompt":"0","completion":"0"}},
          {"id":"openrouter/free","name":null,"pricing":{"prompt":"0","completion":"0","overrides":[]}}
        ]}
        """.utf8)
        let catalog = try RouterCatalog.decode(modelFixture)
        try check(catalog.count == 3 && catalog.filter(\.isFree).count == 2, "OpenRouter-Katalog mit Preis-Overrides, Zahlen und uneinheitlichen Feldern")
        try check(catalog.first { $0.id == "example/paid:free" }?.isFree == false, "Variable Kosten trotz Free-Suffix erkannt")
        let partial = try await HTTP(protocolClasses: [FixtureProtocol.self]).fetch(webURL("fixture.example"), maxBytes: 16)
        try check(partial.truncated && partial.body.count == 16, "HTTP-Größenlimit")
        let english = try await HTTP(protocolClasses: [FixtureProtocol.self]).fetch(webURL("fixture.example/english"))
        try check(SEOAnalyzer.keywords([HTMLPage(english)]).contains {
            $0.group == "Wortkombinationen · Englisch" && $0.title.hasPrefix("project ")
        }, "Englische Wortkombinationen")
        let exhausted = HTTP(limit: 0, protocolClasses: [FixtureProtocol.self])
        do {
            _ = try await exhausted.fetch(webURL("fixture.example"))
            throw Failure(message: "Budget greift nicht")
        } catch is URLError { print("✓ Request-Budget begrenzt") }
        let inFlight = Task {
            try await HTTP(protocolClasses: [FixtureProtocol.self]).fetch(webURL("fixture.example/slow"))
        }
        try await Task.sleep(for: .milliseconds(90))
        inFlight.cancel()
        do {
            _ = try await inFlight.value
            throw Failure(message: "Abbruch greift nicht")
        } catch is CancellationError { print("✓ Laufender HTTP-Abruf lässt sich abbrechen") }

        try await storageAndExport(report)
        print("Offline-Selbsttest abgeschlossen.")
    }

    @MainActor private static func storageAndExport(_ report: Report) throws {
        let schema = Schema([SavedAnalysis.self])
        let directory = FileManager.default.temporaryDirectory.appending(path: "scope-verify-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = ModelConfiguration(schema: schema, url: directory.appending(path: "Scope.store"), cloudKitDatabase: .none)
        do {
            let store = try ModelContainer(for: schema, configurations: [config])
            let record = try SavedAnalysis(report: report)
            record.isFavorite = true
            record.isSaved = true
            store.mainContext.insert(record)
            try store.mainContext.save()
        }
        let reopened = try ModelContainer(for: schema, configurations: [config])
        let records = try reopened.mainContext.fetch(FetchDescriptor<SavedAnalysis>())
        let decoded = try records.first?.report()
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report)) as! [String: Any]
        legacy.removeValue(forKey: "siteIcon")
        let legacyReport = try JSONDecoder().decode(Report.self, from: JSONSerialization.data(withJSONObject: legacy))
        try check(legacyReport.siteIcon == nil && legacyReport.id == report.id, "Bestehende Berichte ohne Favicon bleiben lesbar")
        try check(records.count == 1 && records[0].isFavorite && records[0].isSaved && decoded?.id == report.id,
                  "SwiftData speichert Profil und Markierungen dauerhaft")
        let json = directory.appending(path: "report.json")
        try ReportExport.write(report, format: .json, to: json)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(Report.self, from: Data(contentsOf: json))
        try check(restored.id == report.id && restored.modules.count == report.modules.count, "JSON-Export ist lesbar")
        let pdf = directory.appending(path: "report.pdf")
        try ReportExport.write(report, format: .pdf, to: pdf)
        try check((CGPDFDocument(pdf as CFURL)?.numberOfPages ?? 0) > 1, "PDF-Export mit mehreren gültigen Seiten")
    }

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func check(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try condition() else { throw Failure(message: label) }
        print("✓ \(label)")
    }
}
