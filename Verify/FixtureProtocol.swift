import Foundation

// Test-only fixtures. Production uses the default URLSession protocol handlers.
final class FixtureProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        if url.path() == "/slow" { return }
        let sample = Self.response(url)
        let response = HTTPURLResponse(url: url, statusCode: sample.0, httpVersion: "HTTP/1.1", headerFields: sample.1)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = url.path() == "/favicon.png"
            ? Data(base64Encoded: sample.2)! + Data(repeating: 0, count: 352_000) : Data(sample.2.utf8)
        client.urlProtocol(self, didLoad: data)
        client.urlProtocolDidFinishLoading(self)
    }

    private static func response(_ url: URL) -> (Int, [String: String], String) {
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func query(_ name: String) -> String? { params.first { $0.name == name }?.value }
        func json(_ text: String) -> (Int, [String: String], String) {
            (200, ["Content-Type": "application/json"], text)
        }
        let html = ["Content-Type": "text/html; charset=utf-8"]
        switch url.host() {
        case "fixture.example":
            switch url.path() {
            case "", "/":
                return (200, html.merging([
                    "Server": "nginx/1.24.0", "Strict-Transport-Security": "max-age=31536000",
                    "Content-Security-Policy": "default-src 'self'",
                    "Set-Cookie": "session=do-not-persist; Path=/; Secure; HttpOnly; SameSite=Lax"
                ]) { $1 }, """
                <!doctype html><html lang="de"><head><title>Fixture Studio</title>
                <meta name="description" content="Eine Software für Teams.">
                <meta name="generator" content="WordPress 6.8">
                <meta property="og:site_name" content="Fixture Studio">
                <link rel="canonical" href="https://fixture.example/">
                <link rel="icon" href="/favicon.png" sizes="32x32">
                <link rel="stylesheet" href="/example.css">
                <script src="/example.js"></script>
                <link rel="alternate" hreflang="en" href="https://fixture.example/en">
                <script type="application/ld+json">{"@type":"Organization","legalName":"Fixture Studio GmbH","url":"https://fixture.example"}</script>
                </head><body>
                <nav><p>Hausboot Navigation</p><p>Hausboot Navigation Wartung</p></nav>
                <main><h1>Digitale Software für Teams</h1>
                <p>Unsere Software für Teams vereinfacht tägliche Arbeit und bietet ein flexibles Abonnement.</p>
                <p>Die Software für Teams bündelt Aufgaben im gemeinsamen Arbeitsbereich.</p>
                <img src="/hero.jpg" alt="Team"><img src="/graphic.jpg">
                <a href="/impressum">Impressum</a><a href="/missing">Kaputter Link</a><a href="/hidden">Verboten</a>
                <a href="/ueber-uns">Über uns</a><a href="/press">Presse</a>
                <a href="https://github.com/fixture-studio">GitHub</a>
                <a href="https://www.instagram.com/fixture_studio/?igsh=abc">Instagram</a>
                <a href="https://instagram.com/Fixture_Studio">Instagram Profil</a>
                <a href="https://m.facebook.com/profile.php?id=1234&ref=home">Facebook</a>
                <a href="https://www.facebook.com/people/fixture-studio/1234/">Facebook Site</a>
                <a href="https://apps.apple.com/de/app/fixture/id12345678?l=de">App Store</a>
                <a href="https://apps.apple.com/us/app/fixture-studio/id12345678">Download</a>
                <a href="https://play.google.com/store/apps/details?id=com.fixture.app&hl=de">Play Store</a>
                <a href="https://play.google.com/store/apps/details?gl=us&id=com.fixture.app">Google Play</a>
                <p><a href="/cdn-cgi/l/email-protection"><span data-cfemail="abcd">[email&#160;protected]</span></a></p>
                </main>
                <footer><p>Recht vorbehalten</p><p>Alle Rechte vorbehalten</p><p>Hausboot Navigation</p></footer>
                </body></html>
                """)
            case "/robots.txt":
                return (200, ["Content-Type": "text/plain"], "User-agent: *\nDisallow: /hidden\nSitemap: https://fixture.example/sitemap.xml")
            case "/sitemap.xml":
                return (200, ["Content-Type": "application/xml"], "<urlset><url><loc>https://fixture.example/impressum</loc></url><url><loc>https://fixture.example/partners</loc></url></urlset>")
            case "/impressum":
                return (200, html, """
                <html lang="de"><head><title>Impressum</title><meta name="robots" content="noindex,follow"></head><body><h1>Impressum</h1>
                <p>Fixture Studio GmbH<br>Beispielstraße 7<br>10827 Berlin</p><p>Urheberrechtshinweise</p><p>Urheberrechtshinweise</p>
                <p>Amtsgericht Berlin<br>HRB 123456</p>
                <p>Umsatzsteuer-Identifikationsnummer:<br>DE123456789</p>
                </body></html>
                """)
            case "/favicon.png":
                return (200, ["Content-Type": "image/png"], "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMQD1kGAAGXARI+kVtYAAAAAElFTkSuQmCC")
            case "/example.css":
                return (200, ["Content-Type": "text/css"], "/*! tailwindcss v4.1.7 */ :root{font-family:Geist;} @layer theme,base,components,utilities;")
            case "/example.js":
                return (200, ["Content-Type": "application/javascript"], "/* react.production.js */")
            case "/ueber-uns":
                return (200, html, """
                <html lang="de"><head><title>Über uns</title></head><body>
                <main><h1>Über das Unternehmen</h1><p>Mara Beispiel, Gründerin von Fixture Studio</p></main>
                </body></html>
                """)
            case "/partners":
                return (200, html, """
                <html lang="de"><title>Partner</title><body><main>
                <a href="/partners/pfotenhilfe"><div><span>Offizieller Partner</span><h3 class="sr-only">Pfotenhilfe Nord</h3></div></a>
                <a href="/partners/affiliate-gutscheine">Affiliate Programm</a>
                <section><h2>Tierheime und Organisationen, mit denen wir arbeiten</h2>
                <article><div><h3>Tierheim Am Park</h3><a href="https://tierheim.example/">Website besuchen</a></div></article>
                <article><div><h3>Tierstation West</h3><a href="https://tierstation.example/">Website besuchen</a></div></article>
                </section>
                <section><h2>Affiliate-Partner</h2><div><h3>Werbeanbieter</h3><a href="https://werbung.example/">Website besuchen</a></div></section>
                </main></body></html>
                """)
            case "/press":
                return (200, html, """
                <html lang="de"><title>Presse</title><body><main>
                <a href="https://press.example/fixture?utm_source=press">Artikel lesen</a>
                <a href="https://unrelated.example/article">Artikel lesen</a>
                </main></body></html>
                """)
            case "/en":
                return (200, html, """
                <html lang="en"><title>Planning workspace</title><head><meta name="robots" content="noindex"></head><body>
                <main><h1>Project planning</h1><p>Project planning requires a shared workspace and reliable scheduling.</p>
                <p>Project planning gives everybody a shared workspace for weekly scheduling.</p></main></body></html>
                """)
            case "/english":
                return (200, html, """
                <html lang="en"><title>Planning workspace</title><body>
                <h1>Project planning</h1>
                <p>Project planning requires a shared workspace and reliable scheduling.</p>
                <p>Project planning gives everybody a shared workspace for weekly scheduling.</p>
                </body></html>
                """)
            case "/hidden": return (200, html, "<html><title>Soll nie auftauchen</title></html>")
            default: return (404, html, "<html><title>Nicht gefunden</title></html>")
            }
        case "dns.google":
            let domain = query("name") ?? "fixture.example"
            let type = query("type") ?? ""
            let raw: (Int, String)?
            switch type {
            case "SOA": raw = (6, "ns.fixture.example. postmaster.fixture.example. 1 1 1 1 1")
            case "A": raw = (1, "192.0.2.12")
            case "AAAA": raw = (28, "2001:db8::12")
            case "TXT":
                raw = domain.hasPrefix("_dmarc.") ? (16, "v=DMARC1; p=reject") : (16, "v=spf1 -all")
            case "MX": raw = (15, "10 aspmx.l.google.com.")
            case "NS": raw = (2, "ns.fixture.example.")
            default: raw = nil
            }
            if let raw { return json("{\"Status\":0,\"Answer\":[{\"name\":\"\(domain).\",\"type\":\(raw.0),\"data\":\"\(raw.1)\"}]}") }
            return json("{\"Status\":0,\"Answer\":[]}")
        case "data.iana.org": return json(#"{"services":[[["example"],["https://rdap.fixture.example/"]]]}"#)
        case "rdap.fixture.example":
            return json(#"{"ldhName":"fixture.example","status":["active"],"events":[{"eventAction":"registration","eventDate":"2020-01-01"}]}"#)
        case "stat.ripe.net":
            if url.path().contains("network-info") { return json(#"{"data":{"asns":[64496],"prefix":"192.0.2.0/24"}}"#) }
            return json(#"{"data":{"holder":"Test Network"}}"#)
        case "crt.sh": return json(#"[{"name_value":"app.fixture.example\n*.fixture.example"}]"#)
        case "www.wikidata.org":
            if query("action") == "wbsearchentities" { return json(#"{"search":[{"id":"Q123"}]}"#) }
            if query("ids")?.contains("Q456") == true {
                return json(#"{"entities":{"Q456":{"labels":{"de":{"value":"Mara Beispiel"}},"claims":{"P31":[{"mainsnak":{"datavalue":{"value":{"id":"Q5"}}}}],"P6634":[{"mainsnak":{"datavalue":{"value":"mara-beispiel"}}}] }},"Q789":{"labels":{"de":{"value":"Fixture Holding"}}}}}"#)
            }
            return json(#"""
            {"entities":{"Q123":{"labels":{"de":{"value":"Fixture Studio"}},"claims":{
              "P856":[{"mainsnak":{"datavalue":{"value":"https://fixture.example/"}}}],
              "P112":[{"mainsnak":{"datavalue":{"value":{"id":"Q456"}}}}],
              "P749":[{"mainsnak":{"datavalue":{"value":{"id":"Q789"}}}}],
              "P2139":[{"id":"Q123$xyz","mainsnak":{"datavalue":{"value":{"amount":"+150000","unit":"http://www.wikidata.org/entity/Q4916"}}},
                "qualifiers":{"P585":[{"datavalue":{"value":{"time":"+2025-01-01T00:00:00Z"}}}]},
                "references":[{"snaks":{"P854":[{"datavalue":{"value":"https://fixture.example/report.pdf"}}]}}]}]
            },"sitelinks":{"dewiki":{"title":"Fixture Studio"}}}}}
            """#)
        case "api.github.com":
            return json(#"{"login":"fixture-studio","html_url":"https://github.com/fixture-studio","blog":"https://fixture.example/","public_repos":3}"#)
        case "press.example":
            if url.path() == "/robots.txt" { return (200, ["Content-Type": "text/plain"], "User-agent: *\nAllow: /") }
            return (200, html, """
            <html><title>Fixture Studio stellt Software vor</title><body><article>
            <p>Fixture Studio hat auf einer Veranstaltung eine neue Projektsoftware für kleine Vereine vorgestellt.</p>
            </article></body></html>
            """)
        case "unrelated.example":
            if url.path() == "/robots.txt" { return (200, ["Content-Type": "text/plain"], "User-agent: *\nDisallow: /") }
            return (200, html, "<html><title>Fixture Studio</title><body>Dieser Artikel darf nicht gelesen werden.</body></html>")
        case "api.gdeltproject.org":
            return json(#"{"articles":[{"url":"https://press.example/fixture","title":"Fixture Studio stellt Software vor","domain":"press.example","seendate":"20261201000000"}]}"#)
        case "de.wikipedia.org":
            return json(#"{"query":{"pages":[{"title":"Fixture Studio","extract":"Fixture Studio ist ein fiktives Unternehmen zu Testzwecken."}]}}"#)
        case "api.gleif.org":
            return json(#"{"data":[{"attributes":{"lei":"00000000000000000000","entity":{"legalName":{"name":"Fixture Studio GmbH"},"registeredAs":"HRB 123456"}}}]}"#)
        case "archive.org":
            return json(#"{"archived_snapshots":{"closest":{"available":true,"url":"http://web.archive.org/web/20261201000000/https://fixture.example/","timestamp":"20261201000000"}}}"#)
        case "itunes.apple.com":
            guard url.path() == "/lookup", query("id") == "12345678" else { return json(#"{"results":[]}"#) }
            return json(#"{"results":[{"trackId":12345678,"trackName":"Fixture Studio","trackViewUrl":"https://apps.apple.com/de/app/fixture/id12345678","averageUserRating":4.5,"userRatingCount":34}]}"#)
        default: return (503, [:], "")
        }
    }
}
