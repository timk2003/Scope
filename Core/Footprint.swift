import Foundation

enum FootprintAnalyzer {
    static func analyze(_ pages: [HTMLPage], evidence: OpenResearch, facts: [Finding], http: HTTP) async -> [Finding] {
        guard let home = pages.first else { return [] }
        var seen: Set<String> = []
        var rows: [Finding] = []
        for page in pages {
            let social = page.jsonLD.filter { !schemaTypes($0).contains("Person") }.flatMap { object in
                schemaStrings(object["sameAs"])
            }.compactMap { value in page.resolve(value).map { SiteLink(url: $0, label: "") } }
            for link in page.links + social {
                if let title = category(link, home: home), let normalized = canonical(link.url, category: title),
                   seen.insert(normalized.key).inserted {
                    rows.append(Finding(group: "Website-Verweise", title: title, value: display(link),
                                        source: page.source, confidence: .confirmed,
                                        detail: "Die ausgewertete Seite verweist auf dieses Ziel.", link: normalized.url))
                }
            }
        }
        let wikiSource = evidence.research.first { $0.group == "Offene Daten" && $0.source?.name == "Wikidata" }?.source
        for link in evidence.externalLinks {
            if let title = category(link, home: home), let normalized = canonical(link.url, category: title),
               seen.insert(normalized.key).inserted {
                rows.append(Finding(group: "Externe Profile", title: title, value: display(link), source: wikiSource,
                                    confidence: .probable, detail: "Profilangabe in Wikidata", link: normalized.url))
            }
        }
        let brand = home.meta("og:site_name") ?? registrableHint(home.http.url.host() ?? "")
        let appIDs = rows.filter { $0.title == "Apple App Store" }.compactMap { $0.link?.lastPathComponent }
            .compactMap { capture(#"^id(\d+)$"#, in: $0) }
        async let snapshot = wayback(home, http: http)
        async let apps = appStore(brand: brand, facts: facts, home: home, linkedIDs: Array(appIDs.prefix(5)), http: http)
        let found = await snapshot + apps.filter { finding in
            guard finding.title == "Apple App Store", let url = finding.link,
                  let normalized = canonical(url, category: finding.title) else { return true }
            return seen.insert(normalized.key).inserted
        }
        if rows.isEmpty {
            rows.append(unavailable("Website-Verweise", "Profile und Plattformen",
                                    "Keine passenden Verweise in der Stichprobe gefunden", source: home.source))
        }
        return Array(rows.prefix(100)) + found
    }

    static func canonical(_ url: URL, category: String) -> (key: String, url: URL)? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let host = parts.host else { return nil }
        let segments = url.path().split(separator: "/").map(String.init)
        let first = segments.first?.lowercased() ?? ""
        let original = parts.queryItems ?? []
        parts.fragment = nil
        parts.queryItems = nil
        func value(_ key: String) -> String? { original.first { $0.name.lowercased() == key }?.value }
        switch category {
        case "Instagram":
            guard !first.isEmpty else { return nil }
            parts.host = "www.instagram.com"
            parts.path = "/" + first + "/"
        case "Facebook":
            parts.host = "www.facebook.com"
            if first == "profile.php" || first == "pages" || first == "people" {
                let id = first == "profile.php" ? value("id") : segments.last
                guard let id, !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
                parts.path = "/profile.php"
                parts.queryItems = [URLQueryItem(name: "id", value: id)]
            } else {
                guard !first.isEmpty else { return nil }
                parts.path = segments.prefix(first == "groups" ? 2 : 1).map { "/" + $0.lowercased() }.joined()
            }
        case "Apple App Store":
            guard let appID = segments.reversed().compactMap({ capture(#"^id([0-9]+)$"#, in: $0) }).first else { return nil }
            let locale = segments.first.flatMap { $0.count == 2 ? "/" + $0.lowercased() : nil } ?? ""
            let target = URL(string: "https://apps.apple.com" + locale + "/app/id" + appID)!
            return (category + ":" + appID, target)
        case "Google Play Store":
            guard let id = value("id"), id.range(of: #"^[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)+$"#, options: .regularExpression) != nil else { return nil }
            let target = endpoint("https://play.google.com/store/apps/details", ["id": id])
            return (category + ":" + id, target)
        case "X":
            guard !first.isEmpty else { return nil }
            parts.host = "x.com"
            parts.path = "/" + first
        case "LinkedIn":
            guard segments.count > 1 else { return nil }
            parts.host = "www.linkedin.com"
            parts.path = "/" + segments.prefix(2).joined(separator: "/").lowercased()
        default:
            parts.host = host.lowercased()
            if !segments.isEmpty { parts.path = "/" + segments.joined(separator: "/") }
            let keep = original.filter {
                !["fbclid", "gclid", "igsh", "igshid", "ref", "ref_src"].contains($0.name.lowercased())
                    && !$0.name.lowercased().hasPrefix("utm_")
            }
            if !keep.isEmpty { parts.queryItems = keep.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") } }
        }
        parts.scheme = "https"
        if parts.port == 80 || parts.port == 443 { parts.port = nil }
        return parts.url.map { (category + ":" + $0.absoluteString, $0) }
    }

    private static func display(_ link: SiteLink) -> String {
        if (2...100).contains(link.label.count) { return link.label }
        return link.url.absoluteString
    }

    static func category(_ link: SiteLink, home: HTMLPage) -> String? {
        guard let host = link.url.host()?.lowercased() else { return nil }
        let path = link.url.path().lowercased()
        let parts = path.split(separator: "/")
        let first = parts.first.map(String.init) ?? ""
        func domain(_ root: String) -> Bool { host == root || host.hasSuffix("." + root) }
        guard !["share", "shares", "sharer", "sharer.php", "sharing", "intent", "login", "watch", "embed", "dialog"].contains(first) else { return nil }
        if domain("linkedin.com"), ["company", "school", "jobs", "showcase"].contains(first), parts.count > 1 {
            return first == "jobs" ? "Stellenanzeigen" : "LinkedIn"
        }
        if domain("instagram.com"), !first.isEmpty, !["p", "reel", "explore", "accounts"].contains(first) { return "Instagram" }
        if domain("facebook.com"), !first.isEmpty, !["plugins", "l.php", "help", "reel", "reels", "watch", "photo.php", "story.php"].contains(first) { return "Facebook" }
        if domain("tiktok.com"), first.hasPrefix("@") { return "TikTok" }
        if domain("youtube.com"), first.hasPrefix("@") || ["channel", "user", "c"].contains(first) { return "YouTube" }
        if domain("x.com") || domain("twitter.com"), !first.isEmpty, !["i", "home", "search", "hashtag"].contains(first) { return "X" }
        if domain("github.com"), !first.isEmpty, !["features", "topics", "sponsors", "about"].contains(first) { return "GitHub" }
        if host == "apps.apple.com" || host == "itunes.apple.com", path.contains("/app/") { return "Apple App Store" }
        if host == "play.google.com", path == "/store/apps/details" { return "Google Play Store" }
        if ["trustpilot.com", "trustpilot.de", "kununu.com", "glassdoor.com", "provenexpert.com", "trustedshops.de",
            "g2.com", "capterra.com", "bewertungen.de"].contains(where: domain), !path.isEmpty { return "Bewertungen" }
        if ["presseportal.de", "openpr.de", "prnewswire.com", "businesswire.com", "ots.at"].contains(where: domain), !path.isEmpty {
            return "Presseportal"
        }
        if ["stepstone.de", "indeed.com", "indeed.de", "join.com", "personio.de", "lever.co",
            "greenhouse.io", "ashbyhq.com", "workable.com"].contains(where: domain), !path.isEmpty { return "Stellenanzeigen" }
        if ["gelbeseiten.de", "dasoertliche.de", "yelp.com", "northdata.de", "dnb.com", "crunchbase.com",
            "11880.com", "wlw.de", "europages.com"].contains(where: domain), !path.isEmpty { return "Branchenverzeichnis" }
        if sameOrigin(link.url, home.http.url) {
            let route = (routeLanguage(link.url) == nil ? parts.first : parts.dropFirst().first).map(String.init) ?? first
            if ["karriere", "career", "jobs", "stellenangebote"].contains(route) { return "Stellenanzeigen" }
            if ["press", "presse", "newsroom", "news"].contains(route) { return "Unternehmenspresse" }
        }
        return nil
    }

    private struct Archive: Decodable {
        struct Snapshot: Decodable { let available: Bool; let url: String?; let timestamp: String? }
        let archived_snapshots: [String: Snapshot]
    }

    private static func wayback(_ home: HTMLPage, http: HTTP) async -> [Finding] {
        let url = endpoint("https://archive.org/wayback/available", ["url": home.http.url.absoluteString])
        let source = Source(name: "Internet Archive", url: url)
        do {
            let response = try await http.fetch(url, maxBytes: 120_000, timeout: 8)
            let data = try response.json(Archive.self)
            if let snapshot = data.archived_snapshots["closest"], snapshot.available, let raw = snapshot.url,
               var parts = URLComponents(string: raw), parts.host == "web.archive.org" {
                parts.scheme = "https"
                let date = snapshot.timestamp.flatMap { value -> String? in
                    guard value.count >= 8 else { return nil }
                    return "\(value.prefix(4))-\(value.dropFirst(4).prefix(2))-\(value.dropFirst(6).prefix(2))"
                }
                return [Finding(group: "Archive", title: "Wayback Machine", value: date ?? "Snapshot verfügbar",
                                source: Source(name: "Internet Archive", url: url, retrievedAt: response.date), link: parts.url)]
            }
            return [unavailable("Archive", "Wayback Machine", "Kein Snapshot für diese URL gemeldet", source: source)]
        } catch { return [unavailable("Archive", "Wayback Machine", error.localizedDescription, source: source)] }
    }

    private struct Store: Decodable {
        struct App: Decodable {
            let trackId: Int?
            let trackName: String?
            let trackViewUrl: String?
            let sellerName: String?
            let sellerUrl: String?
            let primaryGenreName: String?
            let averageUserRating: Double?
            let userRatingCount: Int?
        }
        let results: [App]
    }

    private static func appStore(brand: String, facts: [Finding], home: HTMLPage, linkedIDs: [String], http: HTTP) async -> [Finding] {
        let german = home.first("html")?["lang"]?.hasPrefix("de") == true || (home.http.url.host()?.hasSuffix(".de") == true)
        let country = german ? "de" : "us"
        let url = linkedIDs.isEmpty
            ? endpoint("https://itunes.apple.com/search", [
                "term": String(brand.prefix(100)), "country": country, "media": "software", "entity": "software", "limit": "10"
            ])
            : endpoint("https://itunes.apple.com/lookup", ["id": linkedIDs.joined(separator: ","), "country": country])
        let source = Source(name: "Apple iTunes Search API", url: url)
        do {
            let response = try await http.fetch(url, maxBytes: 500_000, timeout: 8)
            let results = try response.json(Store.self).results
            let names = Set(facts.filter { $0.title == "Unternehmensname" && $0.confidence != .unavailable }.map { organizationName($0.value) })
            let target = home.http.url.host()?.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
            let exact = results.flatMap { app -> [Finding] in
                guard let track = app.trackViewUrl, let link = URL(string: track), isWebURL(link),
                      link.host() == "apps.apple.com" || link.host() == "itunes.apple.com" else { return [] }
                let sellerHost = app.sellerUrl.flatMap { URL(string: $0)?.host() }?
                    .replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
                let seller = app.sellerName.map(organizationName)
                let sameWebsite = target != nil && target == sellerHost
                let officialLink = app.trackId.map { linkedIDs.contains(String($0)) } ?? false
                guard officialLink || (linkedIDs.isEmpty && (sameWebsite || (seller.map(names.contains) ?? false))) else { return [] }
                let receipt = Source(name: source.name, url: source.url, retrievedAt: response.date)
                let confidence: Confidence = officialLink || sameWebsite ? .confirmed : .probable
                var rows = [Finding(group: "Externe Profile", title: "Apple App Store", value: app.trackName ?? track,
                                    source: receipt, confidence: confidence,
                                    detail: [app.sellerName, app.primaryGenreName].compactMap { $0 }.joined(separator: " · "),
                                    link: link, origin: .external)]
                if let rating = app.averageUserRating, let count = app.userRatingCount, count > 0, (0...5).contains(rating) {
                    rows.append(Finding(group: "App-Bewertungen", title: app.trackName ?? "Apple App Store",
                                        value: "\(rating)/5 · n=\(count) · \(country.uppercased())", source: receipt,
                                        confidence: confidence, link: link, origin: .external))
                }
                return rows
            }
            if exact.isEmpty && !linkedIDs.isEmpty {
                return [unavailable("App-Bewertungen", "Apple App Store", "Keine App-Store-Daten für die verlinkte App im abgefragten Land.", source: source)]
            }
            return exact.isEmpty ? [unavailable("Externe Profile", "Apple App Store",
                                               "Keine Suchtreffer mit passender Anbieterwebsite oder passendem Anbieternamen", source: source)] : exact
        } catch { return [unavailable("Externe Profile", "Apple App Store", error.localizedDescription, source: source)] }
    }
}
