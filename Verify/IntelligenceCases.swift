import Foundation

extension Verify {
    static func intelligenceCases(_ fingerprints: [Fingerprint]) async throws {
        let home = HTMLPage(sample("https://signal.example/", """
        <html lang="en"><title>Signal Studio</title><body><main>
        <script type="application/ld+json">
          {"@context":"https://schema.org","@graph":[
            {"@type":"Organization","name":"Signal Studio","url":"https://signal.example/",
             "founder":{"@id":"#mara"},"parentOrganization":{"@type":"Organization","name":"Harbor Group","url":"https://harbor.example/"},
             "numberOfEmployees":{"value":75}},
            {"@id":"#mara","@type":"Person","name":"Mara Example","jobTitle":"Chief Executive Officer",
             "worksFor":{"@type":"Organization","name":"Signal Studio","url":"https://signal.example/"},
             "sameAs":"https://www.linkedin.com/in/mara-example",
             "alumniOf":{"@type":"CollegeOrUniversity","name":"Example University"},
             "birthDate":"1990-01-01","address":"Never save this private address"},
            {"@type":"Person","name":"Mara Example","jobTitle":"Unrelated author",
             "worksFor":{"@type":"Organization","name":"Unrelated","url":"https://unrelated.example/"},
             "sameAs":"https://www.linkedin.com/in/unrelated-namesake"}
          ]}
        </script>
        <a href="/pricing">Pricing</a><a href="/contact">Contact</a><a href="/blog">Blog</a>
        <a href="/affiliates">Affiliate program</a>
        </main></body></html>
        """))
        let contact = HTMLPage(sample("https://signal.example/contact", """
        <html><title>Contact</title><body><main>
          <a href="mailto:sales@signal.example?subject=Hello">Sales</a>
          <a href="mailto:sales@signal.example">Sales inquiry</a>
          <a href="mailto:person@unrelated.example">Outside contact</a>
          <a href="tel:+49-30-55512345">Support</a>
          <form id="contact"><input type="email" name="email"><textarea name="message"></textarea></form>
        </main></body></html>
        """))
        let pricing = HTMLPage(sample("https://signal.example/pricing", """
        <html><title>Pricing</title><body><main>
         <h2>Plans</h2>
         <h3>Pro</h3><div><span>19,99&nbsp;€</span><span>/ Monat</span></div>
         <h3>Lifetime</h3><p>EUR 199 one-time</p>
         <script type="application/ld+json">
         {"@type":"Product","name":"Studio Desk","offers":{"@type":"AggregateOffer","lowPrice":"99","highPrice":"199","priceCurrency":"EUR"}}
         </script>
        </main></body></html>
        """))
        let site = Site(home: home, pages: [home, contact, pricing], crawlFindings: [], robots: Robots(""))
        let company = CompanyAnalyzer.analyze(site.pages)
        let people = await PeopleAnalyzer.analyze(site: site, company: company, external: OpenResearch(), http: HTTP(limit: 0))
        try check(people.count == 1 && people[0].roles.contains { $0.value == "Gründer" } && people[0].linkedIn?.path().hasSuffix("mara-example") == true,
                  "Personenprofil anhand Organisationsbezug, ohne namensgleichen fremden Autor")
        try check(people[0].evidence.allSatisfy { !$0.value.contains("private address") && !$0.value.contains("1990-01-01") },
                  "Keine privaten Personendaten aus JSON-LD")
        let contacts = ContactAnalyzer.analyze(site.pages, people: people, name: "Signal Studio")
        try check(contacts.filter { $0.kind == .email }.count == 1 && contacts.contains { $0.link?.scheme == "mailto" },
                  "Geschäftliche Mailadresse dedupliziert und Privatkontakt ausgeschlossen")
        try check(contacts.contains { $0.kind == .form } && contacts.contains { $0.kind == .phone && $0.function == "Support" },
                  "Kontaktformular und Support-Telefon erkannt")
        var data = BusinessAnalyzer.analyze(site: site, company: company, research: [], external: OpenResearch())
        try check(data.offers.contains { $0.name == "Pro" && $0.amount == Decimal(string: "19.99") && $0.billing == "P1M" },
                  "Preistabelle liest monatliche Preise aus sichtbaren Karten")
        try check(data.offers.contains { $0.name == "Studio Desk" && $0.amount == 99 && $0.upperAmount == 199 },
                  "Strukturierte Produktpreise mit Bereich")
        try check(data.relations.contains { $0.title == "Muttergesellschaft" && $0.value == "Harbor Group" }
                  && data.finances.contains { $0.title == "Mitarbeiterzahl" && $0.value == "75" }, "Belegte Organisationsbeziehung und Kennzahl")
        try check(data.marketing.contains { $0.title == "Affiliate-Programm" }, "Affiliate-Programm anhand öffentlichem Verweis")
        data.people = people
        data.contacts = contacts
        let first = Report(input: home.http.url, finalURL: home.http.url, title: "Signal Studio", modules: [:], intelligence: data)
        data.offers = data.offers.map { offer in
            guard offer.name == "Pro" else { return offer }
            return PublicOffer(name: offer.name, amount: 25, currency: offer.currency, billing: offer.billing,
                               market: offer.market, source: offer.source)
        }
        let second = Report(input: home.http.url, finalURL: home.http.url, title: "Signal Studio", modules: [:], intelligence: data)
        let changes = SnapshotDiff.compare(first, second)
        try check(changes.count == 1 && changes[0].group == "Öffentliche Preise"
                  && changes[0].before.first?.value.contains("19.99") == true, "Zeitvergleich erkennt einen Preiswechsel mit Quelle")
        try check(SnapshotDiff.compare(first, first).isEmpty, "Unveränderte Befunde erscheinen nicht im Zeitvergleich")
        let encoded = try JSONEncoder().encode(first)
        let decoded = try JSONDecoder().decode(Report.self, from: encoded)
        try check(decoded.intelligence?.people.first?.id == people.first?.id, "Erweiterte Berichte werden verlustfrei gespeichert")
        let legacy = Report(input: home.http.url, finalURL: home.http.url, title: "Alt", modules: [:])
        try check(SnapshotDiff.compare(legacy, first).isEmpty, "Alte Berichte erzeugen keine falschen neuen Personen oder Preise")

        let wordpress = HTMLPage(sample("https://cms.example/", """
        <html><head><meta name="generator" content="WordPress 7.3-alpha-66084">
        <link rel="stylesheet" href="/wp-content/themes/acme-child/style.css">
        <script src="/wp-content/plugins/contact-form-7/includes/js/index.js?ver=6.0.4"></script>
        </head><body></body></html>
        """))
        let css = sample("https://cms.example/wp-content/themes/acme-child/style.css", """
        /*
        Theme Name: Acme Child
        Author: Acme Studio
        Template: acme
        Version: 2.4.0
        */
        """, type: "text/css")
        let detectedWP = TechnologyAnalyzer.analyze([wordpress], fingerprints: fingerprints, assets: [css])
        try check(detectedWP.first(where: { $0.title == "WordPress" })?.technology?.versions == ["7.3-alpha-66084"],
                  "WordPress Generator erhält eine belegte Vorabversion vollständig")
        let wp = PlatformAnalyzer.analyze([wordpress], tech: detectedWP, assets: [css], browser: .disabled)
        try check(wp.contains { $0.title == "Theme-Version" && $0.value == "2.4.0" }
                  && wp.contains { $0.title == "Parent-Theme eines Child-Themes" && $0.value == "acme" }
                  && wp.contains { $0.title == "Formulare" && $0.value == "contact-form-7" },
                  "WordPress Theme-Header, Child-Theme und öffentlich referenziertes Plugin")
        try check(!wp.contains { $0.title == "Plugin-Version" }, "Cache-Parameter allein gilt nicht als verifizierte Plugin-Version")
        let shopify = HTMLPage(sample("https://shop.example/", """
        <html lang="en-US"><head>
         <script>window.Shopify=window.Shopify||{};Shopify.shop="example.myshopify.com"; Shopify.theme = {"name":"Shore","schema_version":"3.5.0"};</script>
         <script src="https://cdn.shopify.com/shopifycloud/shopify/assets/storefront.js"></script>
         <script src="https://cdn.judge.me/widget/init.js"></script>
         <script type="application/ld+json">{"@type":"Product","name":"Shoe","offers":{"@type":"Offer","price":"89","priceCurrency":"USD"}}</script>
        </head><body></body></html>
        """))
        let detectedShop = TechnologyAnalyzer.analyze([shopify], fingerprints: fingerprints)
        let shop = PlatformAnalyzer.analyze([shopify], tech: detectedShop, assets: [], browser: .disabled)
        try check(shop.contains { $0.title == "Shopify-Theme" && $0.value == "Shore" }
                  && shop.contains { $0.value == "Judge.me" } && shop.contains { $0.value == "USD" },
                  "Shopify Theme, Bewertungsanbieter und belegte Produktwährung")
        let shopCDN = HTMLPage(sample("https://publisher.example/", """
        <html><body><img src="https://cdn.shopify.com/s/files/photo.jpg"><script src="https://cdn.shopify.com/example.js"></script></body></html>
        """))
        try check(!TechnologyAnalyzer.analyze([shopCDN], fingerprints: fingerprints).contains { $0.title == "Shopify" },
                  "Ein Shopify-CDN-Verweis allein weist keinen Shopify-Shop nach")
        let webflow = HTMLPage(sample("https://webflow.example/", """
        <html data-wf-site="64ab1276ca3dc21b4ee12345" data-wf-page="64ab1276ca3dc21b4ee12346">
         <head><meta name="generator" content="Webflow"><link rel="stylesheet" href="https://cdn.prod.website-files.com/64ab1276ca3dc21b4ee12345/site.webflow.css"></head>
         <body><form data-wf-page-id="64ab1276ca3dc21b4ee12346"><input type="email"></form></body>
        </html>
        """))
        let detectedWebflow = TechnologyAnalyzer.analyze([webflow], fingerprints: fingerprints)
        let flow = PlatformAnalyzer.analyze([webflow], tech: detectedWebflow, assets: [], browser: .disabled)
        try check(flow.contains { $0.title == "Webflow-Site-ID" } && flow.contains { $0.value == "Webflow Forms" },
                  "Webflow Site-ID und Formularintegration")
        let failed = try JSONDecoder().decode(RouterReply.self, from: Data(#"{"choices":[],"error":{"code":"429","message":"Provider rate limited"}}"#.utf8))
        try check(failed.providerError?.status == 429 && failed.text == nil, "OpenRouter-Fehler im Antwortkörper")
        let valid = try JSONDecoder().decode(RouterReply.self, from: Data(#"{"choices":[{"finish_reason":"stop","message":{"content":[{"type":"text","text":"Quelle [S1]"}]}}]}"#.utf8))
        try check(valid.text == "Quelle [S1]", "OpenRouter akzeptiert strukturierte Textteile")
    }

    private static func sample(_ address: String, _ text: String, type: String = "text/html") -> HTTPPage {
        HTTPPage(url: URL(string: address)!, status: 200, headers: ["content-type": type],
                 body: Data(text.utf8), truncated: false, seconds: 0, date: .now, redirects: [],
                 certificate: nil, transport: nil, encoding: "utf-8")
    }
}
