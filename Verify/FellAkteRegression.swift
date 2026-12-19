import Foundation

extension Verify {
    static func fellAkteBuild(_ directory: String, fingerprints: [Fingerprint]) async throws {
        let build = URL(fileURLWithPath: directory, isDirectory: true)
        let server = build.appending(path: "server/app", directoryHint: .isDirectory)
        let base = URL(string: "https://fellakte.de")!
        func read(_ file: URL, url: URL, limit: Int, type: String) throws -> HTTPPage {
            let data = try Data(contentsOf: file)
            return HTTPPage(url: url, status: 200, headers: ["content-type": type],
                            body: Data(data.prefix(limit)), truncated: data.count > limit, seconds: 0,
                            date: .now, redirects: [], certificate: nil, transport: nil, encoding: "utf-8")
        }
        let paths = ["de", "en", "de/ueber-uns", "de/partners", "de/presse", "de/impressum", "de/datenschutz", "de/preise"]
        let pages = try paths.map { path in
            HTMLPage(try read(server.appending(path: path + ".html"), url: base.appending(path: path),
                              limit: path == "de" ? 750_000 : 525_000, type: "text/html"))
        }
        let home = pages[0]
        let site = Site(home: home, pages: pages, crawlFindings: [], robots: Robots(""))
        let assets = TechnologyAnalyzer.assetURLs(for: site).compactMap { url -> HTTPPage? in
            let path = url.path()
            guard path.hasPrefix("/_next/static/") else { return nil }
            return try? read(build.appending(path: String(path.dropFirst("/_next/".count))),
                             url: url, limit: 570_000,
                             type: url.pathExtension == "css" ? "text/css" : "application/javascript")
        }
        let rows = TechnologyAnalyzer.analyze(pages, fingerprints: fingerprints, assets: assets)
        print("FellAkte · lokaler Next.js-Build · \(pages.count) HTML-Seiten · \(assets.count) CSS/JS")
        for finding in rows where finding.technology != nil {
            print("  \(finding.title): \(finding.value)")
        }
        let names = Set(rows.map(\.title))
        let required = ["Next.js", "React", "Lucide", "Open Graph", "Priority Hints", "Tailwind CSS",
                        "Framer Motion", "Fredoka", "Geist", "Geist Mono"]
        let missing = required.filter { !names.contains($0) }
        guard missing.isEmpty else {
            throw NSError(domain: "FellAkteRegression", code: 1, userInfo: [NSLocalizedDescriptionKey: "Fehlende Signale: " + missing.joined(separator: ", ")])
        }
        guard rows.first(where: { $0.title == "Next.js" })?.technology?.versions == ["16.4.6"] else {
            throw NSError(domain: "FellAkteRegression", code: 2, userInfo: [NSLocalizedDescriptionKey: "Next.js 16.4.6 wurde im App-Bundle nicht genau nachgewiesen."])
        }
        let dev = build.appending(path: "dev/static/chunks")
        if let boot = try? FileManager.default.contentsOfDirectory(at: dev, includingPropertiesForKeys: nil).first(where: {
            $0.lastPathComponent.hasPrefix("turbopack-") && $0.pathExtension == "js"
        }) {
            let url = base.appending(path: "/_next/static/chunks/" + boot.lastPathComponent)
            let asset = try read(boot, url: url, limit: 240_000, type: "application/javascript")
            let separately = TechnologyAnalyzer.analyze([], fingerprints: fingerprints, assets: [asset])
            guard separately.contains(where: { $0.title == "Turbopack" && $0.technology?.evidence.contains {
                $0.method == "JavaScript-Bundle"
            } == true }) else { throw AnalysisError.invalidResponse }
            print("  Turbopack: direkter Beleg im separaten lokalen Dev-Bundle")
        }
        let facts = CompanyAnalyzer.analyze(pages)
        let local = ResearchAnalyzer.local(pages)
        let expanded = BusinessAnalyzer.analyze(site: site, company: facts, research: local, external: OpenResearch())
        let people = await PeopleAnalyzer.analyze(site: site, company: facts, external: OpenResearch(), http: HTTP(limit: 0))
        let contacts = ContactAnalyzer.analyze(pages, people: people, name: facts.first { $0.title == "Unternehmensname" }?.value)
        try check(people.contains { person in person.roles.contains { $0.value == "Gründer" } },
                  "FellAkte · explizites Gründerprofil")
        try check(!contacts.isEmpty, "FellAkte · veröffentlichte geschäftliche Kontakte")
        try check(expanded.offers.contains { $0.currency == "EUR" && $0.billing == "P1M" && $0.amount > 0 },
                  "FellAkte · tatsächlich veröffentlichter Monatstarif")
        try check(expanded.relations.contains { $0.title == "Partnerschaften" },
                  "FellAkte · belegte Organisationen von der Partnerseite")
        print("  Personen: \(people.count), Kontaktwege: \(contacts.count), Preise: \(expanded.offers.count), Beziehungen: \(expanded.relations.count)")
        print("  Transport und CDN werden nur aus Netzwerkbeobachtungen bestätigt.")
    }
}
