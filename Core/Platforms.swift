import Foundation

enum PlatformAnalyzer {
    private static let platforms: Set<String> = ["WordPress", "WooCommerce", "Shopify", "Webflow", "Wix", "Squarespace",
                                                "Framer", "Ghost", "Shopware", "Magento", "Magento Open Source"]
    private static let wpKinds: [(String, [String])] = [
        ("Page Builder", ["elementor", "elementor-pro", "js_composer", "beaver-builder-lite-version", "bricks", "divi-builder", "siteorigin-panels"]),
        ("E-Commerce", ["woocommerce", "woocommerce-subscriptions"]),
        ("SEO", ["wordpress-seo", "wordpress-seo-premium", "seo-by-rank-math", "all-in-one-seo-pack", "wp-seopress"]),
        ("Analytics", ["google-site-kit", "google-analytics-for-wordpress", "matomo", "wp-statistics"]),
        ("Performance", ["wp-rocket", "litespeed-cache", "autoptimize", "w3-total-cache", "wp-super-cache", "perfmatters"]),
        ("Formulare", ["contact-form-7", "wpforms-lite", "wpforms", "gravityforms", "fluentform", "ninja-forms"]),
        ("Consent Management", ["complianz-gdpr", "cookie-law-info", "cookie-notice", "borlabs-cookie"])
    ]
    private static let commerceApps: [(String, String, [String])] = [
        ("Judge.me", "Bewertungen", ["judge.me", "judgeme-assets.com"]),
        ("Yotpo", "Bewertungen", ["yotpo.com"]),
        ("Loox", "Bewertungen", ["loox.io", "loox.app"]),
        ("Okendo", "Bewertungen", ["okendo.io"]),
        ("Recharge", "Abonnements", ["rechargepayments.com", "rechargecdn.com"]),
        ("Skio", "Abonnements", ["skio.com"]),
        ("Loop Subscriptions", "Abonnements", ["loopwork.co"]),
        ("Rebuy", "Upselling", ["rebuyengine.com"]),
        ("Klaviyo", "E-Mail-Marketing", ["klaviyo.com"]),
        ("Omnisend", "E-Mail-Marketing", ["omnisend.com", "omnisnippet1.com"]),
        ("Smile.io", "Loyalty", ["smile.io"]),
        ("LoyaltyLion", "Loyalty", ["loyaltylion.com"])
    ]

    static func analyze(_ pages: [HTMLPage], tech: [Finding], assets: [HTTPPage], browser: BrowserOutcome) -> [Finding] {
        let detected = tech.filter { $0.technology != nil && $0.confidence != .unavailable && platforms.contains($0.title) }
        guard !detected.isEmpty, let home = pages.first else { return [] }
        var rows: [Finding] = []
        func add(_ platform: String, _ field: String, _ value: String?, source: Source, link: URL? = nil,
                 confidence: Confidence = .confirmed, detail: String? = nil) {
            guard let value, !value.cleaned.isEmpty, value.count <= 250 else { return }
            rows.append(Finding(group: platform, title: field, value: value.cleaned, source: source,
                                confidence: confidence, detail: detail, link: link, origin: .observed))
        }
        let documentResources = pages.flatMap { page in page.resources.compactMap { page.resolve($0).map { ($0, page.source) } } }
        let runtimeResources: [(URL, Source)]
        if case .observed(let snapshot, let source) = browser {
            runtimeResources = snapshot.timings.compactMap { timing in
                guard ["script", "link", "css"].contains(timing.kind), let url = URL(string: timing.url), isWebURL(url) else { return nil }
                return (url, source)
            }
        } else { runtimeResources = [] }
        var seen: Set<URL> = []
        let resources = (runtimeResources + assets.map { ($0.url, $0.source) } + documentResources)
            .filter { seen.insert($0.0).inserted }
        let versions = #"([0-9]{1,6}(?:\.[0-9]{1,6}){1,3}(?:[-+][\w.-]{1,50})?)"#
        for platform in detected {
            let group = platform.title
            if let versions = platform.technology?.versions, !versions.isEmpty, let source = platform.source {
                add(group, "Plattformversion", versions.joined(separator: " / "), source: source, confidence: platform.confidence)
            }
            switch group {
            case "WordPress", "WooCommerce":
                if group == "WordPress" {
                    for (url, source) in resources where companyHost(url) == companyHost(home.http.url) {
                        let path = url.path()
                        if let slug = capture(#"/wp-content/themes/([a-z0-9_-]+)/"#, in: path) {
                            add(group, "Theme-Ressourcen", slug, source: source, link: url, detail: path)
                        }
                        if let slug = capture(#"/wp-content/plugins/([a-z0-9_-]+)/"#, in: path) {
                            let category = wpKinds.first { $0.1.contains(slug.lowercased()) }?.0 ?? "Plugin"
                            let detail = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                                .first { $0.name == "ver" }?.value.flatMap { capture("^" + versions + "$", in: $0) }
                            add(group, category, slug, source: source, link: url,
                                detail: detail.map { "Ressourcenversion · " + $0 } ?? path)
                        }
                    }
                    let primaryThemes = Set(home.all("link").compactMap { element -> String? in
                        guard element["rel"]?.lowercased().split(separator: " ").contains("stylesheet") == true,
                              let link = element["href"].flatMap(home.resolve),
                              companyHost(link) == companyHost(home.http.url) else { return nil }
                        return capture(#"/wp-content/themes/([a-z0-9_-]+)/"#, in: link.path())
                    })
                    if primaryThemes.count == 1, let theme = primaryThemes.first {
                        add(group, "Aktiv eingebundenes Theme", theme, source: home.source, confidence: .probable)
                    }
                    for asset in assets where asset.url.lastPathComponent == "style.css"
                        && companyHost(asset.url) == companyHost(home.http.url)
                        && capture(#"/wp-content/themes/([a-z0-9_-]+)/style\.css$"#, in: asset.url.path()) != nil {
                        let prefix = String(asset.text.prefix(8000))
                        guard let header = capture(#"(?s)^\s*/\*(.*?)\*/"#, in: prefix),
                              let name = capture(#"(?m)^[\s*]*Theme Name:\s*([^\r\n]+)"#, in: header) else { continue }
                        add(group, "Theme-Metadaten", name, source: asset.source, detail: asset.url.path())
                        let fields = [("Author", "Theme-Entwickler", #"([^\r\n]+)"#),
                                      ("Template", "Parent-Theme eines Child-Themes", #"([a-z0-9_-]+)"#),
                                      ("Version", "Theme-Version", versions)]
                        for (key, label, pattern) in fields {
                            add(group, label, capture("(?m)^[ \\t*]*" + key + ":[ \\t]*" + pattern, in: header),
                                source: asset.source, detail: name)
                        }
                    }
                    for asset in assets {
                        guard let slug = capture(#"/wp-content/plugins/([a-z0-9_-]+)/"#, in: asset.url.path()) else { continue }
                        let prefix = String(asset.text.prefix(4500))
                        guard let banner = capture(#"(?s)^\s*/\*!?(.*?)\*/"#, in: prefix) else { continue }
                        if let name = capture(#"(?m)^[ \t*]*Plugin Name:[ \t]*([^\r\n]+)"#, in: banner),
                           let release = capture("(?m)^[ \\t*]*Version:[ \\t]*" + versions, in: banner) {
                            add(group, "Plugin-Version", name.cleaned + " · " + release, source: asset.source, detail: slug)
                        } else {
                            let name = NSRegularExpression.escapedPattern(for: slug)
                            if let release = capture("(?m)^[ \\t*]*" + name + "[ \\t]*(?:[-–][ \\t]*)?v" + versions + "(?:\\s|$)", in: banner) {
                                add(group, "Plugin-Version", slug + " · " + release, source: asset.source, detail: "Versionsbanner im Bundle")
                            }
                        }
                    }
                } else {
                    for (url, source) in resources where url.path().lowercased().contains("/woocommerce/") {
                        add(group, "Shop-Ressource", url.lastPathComponent, source: source, link: url)
                        if rows.filter({ $0.group == group }).count >= 6 { break }
                    }
                }
            case "Shopify":
                for script in home.all("script").prefix(180) where script.text.contains("Shopify.theme") {
                    guard let json = capture(#"(?s)Shopify\.theme\s*=\s*(\{[^;]{1,1200}?\})\s*;"#, in: script.text),
                          let theme = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { continue }
                    add(group, "Shopify-Theme", theme["name"] as? String ?? theme["schema_name"] as? String, source: home.source)
                    add(group, "Theme-Version", theme["schema_version"] as? String, source: home.source)
                }
                for (url, source) in resources {
                    let host = companyHost(url) ?? ""
                    let path = url.path().lowercased()
                    for (name, category, suffixes) in commerceApps
                        where suffixes.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                        add(group, category, name, source: source, link: url)
                    }
                    if host == "cdn.shopify.com", let slug = capture(#"/extensions/(?:[a-f0-9-]{25,}/)?([a-z0-9_-]{3,80})/(?:assets|blocks)/"#, in: path) {
                        add(group, "App-Erweiterung", slug, source: source, link: url)
                    }
                }
                for page in pages {
                    if let html = page.first("html") { add(group, "Sprache", html["lang"], source: page.source) }
                    let variants = page.all("link").compactMap { element -> (String, URL)? in
                        guard element["rel"]?.lowercased() == "alternate", let code = element["hreflang"],
                              code != "x-default", code.count < 25,
                              let link = element["href"].flatMap(page.resolve) else { return nil }
                        return (code, link)
                    }
                    if !variants.isEmpty {
                        let languages = Set(variants.compactMap { $0.0.split(separator: "-").first.map(String.init) }).sorted()
                        add(group, "Shop-Sprachversionen", languages.joined(separator: ", "), source: page.source,
                            detail: variants.prefix(100).map { $0.0 + " · " + $0.1.absoluteString }.joined(separator: "\n"))
                    }
                    for (_, target) in checksForMarkets(page) {
                        add(group, "Im Shop angebotener Markt", target, source: page.source)
                    }
                    for node in page.jsonLD {
                        if schemaTypes(node).contains("Product") {
                            add(group, "Produkt", schemaLabel(node), source: page.source, link: (node["url"] as? String).flatMap(page.resolve))
                        }
                        if let currency = node["priceCurrency"] as? String, currency.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil {
                            add(group, "Währung", currency, source: page.source)
                        }
                    }
                }
            case "Webflow":
                let fields = [("data-wf-site", "Webflow-Site-ID"), ("data-wf-page", "Webflow-Seiten-ID"), ("data-wf-domain", "Webflow-Domain")]
                for (key, title) in fields { add(group, title, home.first("html")?[key], source: home.source) }
                if home.all("form").contains(where: { $0["data-wf-page-id"] != nil || $0["data-wf-element-id"] != nil }) {
                    add(group, "Integration", "Webflow Forms", source: home.source)
                }
            case "Wix":
                let fields = [("wix-site-id", "Wix-Site-ID"), ("wix-meta-site-id", "Wix-Meta-Site-ID")]
                for (key, title) in fields { add(group, title, home.meta(key), source: home.source) }
                for (url, source) in resources where (companyHost(url) == "wixstatic.com" || companyHost(url)?.hasSuffix(".wixstatic.com") == true) {
                    if url.path().contains("/wix-thunderbolt/") { add(group, "Runtime", "Wix Thunderbolt", source: source, link: url) }
                }
            case "Squarespace":
                for script in home.all("script").prefix(180) where script.text.contains("Static.SQUARESPACE_CONTEXT") {
                    let prefix = String(script.text.prefix(125_000))
                    add(group, "Template-ID", capture(#""templateId"\s*:\s*"([a-fA-F0-9]{12,})""#, in: prefix), source: home.source)
                    add(group, "Template-Version", capture(#""templateVersion"\s*:\s*"?([0-9]+(?:\.[0-9]+){1,2})"#, in: prefix), source: home.source)
                }
            case "Framer":
                let nodes = home.elements.filter { $0["data-framer-name"] != nil || $0["data-framer-component-type"] != nil }
                let types = Set(nodes.compactMap { $0["data-framer-component-type"] })
                for type in types.sorted().prefix(12) { add(group, "Komponententyp", type, source: home.source) }
                for (url, source) in resources where companyHost(url) == "framerusercontent.com" && url.pathExtension == "mjs" {
                    add(group, "Framer-Modul", url.lastPathComponent, source: source, link: url)
                }
                add(group, "Generator", home.meta("generator"), source: home.source)
            default:
                if let generator = home.meta("generator"), generator.localizedCaseInsensitiveContains(group.components(separatedBy: " ").first ?? group) {
                    add(group, "Generator", generator, source: home.source)
                }
                let themePatterns = [
                    "Ghost": #"/assets/(?:css|built)/([\w-]+)\.css$"#,
                    "Magento": #"/frontend/([\w-]+/[\w-]+)/"#,
                    "Magento Open Source": #"/frontend/([\w-]+/[\w-]+)/"#,
                    "Shopware": #"/theme/([a-f0-9]{12,})/"#
                ]
                if let pattern = themePatterns[group] {
                    for (url, source) in resources where companyHost(url) == companyHost(home.http.url) {
                        add(group, "Theme-Ressourcen", capture(pattern, in: url.path()), source: source, link: url)
                    }
                }
                let relevant = platform.technology?.evidence.filter { $0.sample.count < 190 } ?? []
                for item in relevant.prefix(5) {
                    add(group, "Plattformbeleg", item.sample, source: item.source, detail: item.method)
                }
            }
            if ["Shopify", "WooCommerce", "Magento", "Magento Open Source", "Shopware"].contains(group) {
                for item in tech where item.technology?.categories.contains(.payments) == true {
                    if let source = item.source {
                        add(group, "Zahlungsintegration", item.title, source: source, link: item.link, confidence: item.confidence)
                    }
                }
            }
            if group == "Shopify" {
                for item in tech where item.technology?.categories.contains(.analytics) == true
                    || item.technology?.categories.contains(.marketing) == true {
                    if let source = item.source {
                        add(group, "Analytics / Marketing", item.title, source: source, link: item.link, confidence: item.confidence)
                    }
                }
            }
            if !rows.contains(where: { $0.group == group }) {
                rows.append(unavailable(group, "Plattformdetails", "Keine zusätzlichen öffentlichen Plattformdetails belegt.", source: platform.source))
            }
        }
        var keys: Set<String> = []
        return rows.filter {
            let key = [$0.group, $0.title, $0.value].joined(separator: "|")
            return keys.insert(key).inserted
        }.prefix(90).map { $0 }
    }

    private static func checksForMarkets(_ page: HTMLPage) -> [(String, String)] {
        guard page.all("form").contains(where: { $0["action"]?.contains("/localization") == true }) else { return [] }
        return page.all("input").compactMap {
            guard $0["name"] == "country_code", let country = $0["value"],
                  country.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) != nil else { return nil }
            return ("country_code", country)
        }
    }
}
