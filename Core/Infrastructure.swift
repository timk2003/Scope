import Foundation

struct InfrastructureResult: Sendable {
    var rows: [Finding] = []
    var mail: [Finding] = []
}

enum InfrastructureAnalyzer {
    private struct DNS: Decodable, Sendable {
        struct Record: Decodable, Sendable { let name: String; let type: Int; let data: String }
        let Status: Int
        let Answer: [Record]?
        let Authority: [Record]?
    }

    private struct Lookup: Sendable {
        let type: String
        let source: Source
        let records: [DNS.Record]
        let authority: [DNS.Record]
        let error: String?
    }

    private static let types: [String: Int] = ["A": 1, "AAAA": 28, "CNAME": 5, "MX": 15, "TXT": 16, "NS": 2, "SOA": 6]

    static func analyze(_ home: HTMLPage, http: HTTP) async -> InfrastructureResult {
        guard let host = home.http.url.host()?.lowercased() else { return InfrastructureResult() }
        let soa = await lookup(host, "SOA", http)
        let zone = (soa.records + soa.authority).first(where: { $0.type == 6 })?
            .name.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let domain = zone.flatMap { host == $0 || host.hasSuffix("." + $0) ? $0 : nil } ?? host
        var result = InfrastructureResult()
        if let zone, zone == domain {
            result.rows.append(Finding(group: "DNS", title: "DNS-Zone", value: domain, source: soa.source))
        }
        let domains = [
            (host, "A"), (host, "AAAA"), (host, "CNAME"), (domain, "MX"),
            (domain, "TXT"), (domain, "NS"), ("_dmarc." + domain, "TXT")
        ]
        let records = await withTaskGroup(of: (Int, Lookup).self) { group in
            for (index, request) in domains.enumerated() {
                group.addTask { (index, await lookup(request.0, request.1, http)) }
            }
            var output: [(Int, Lookup)] = []
            for await entry in group { output.append(entry) }
            return output.sorted { $0.0 < $1.0 }.map(\.1)
        }
        for (index, entry) in records.enumerated() {
            if index != 6 {
                if entry.records.isEmpty {
                    result.rows.append(unavailable("DNS", entry.type, entry.error ?? "Keine Records in der Antwort", source: entry.source))
                } else {
                    result.rows += entry.records.prefix(25).map {
                        Finding(group: "DNS", title: entry.type, value: $0.data, source: entry.source, detail: $0.name)
                    }
                }
            }
        }
        let mx = records[3]
        let spf = records[4]
        let dmarc = records[6]
        result.mail += mailRows("SPF", spf, prefix: "v=spf1")
        result.mail += mailRows("DMARC", dmarc, prefix: "v=dmarc1")
        let selectors = documentedSelectors(home, domain: domain)
        if selectors.isEmpty {
            result.mail.append(unavailable("E-Mail-Sicherheit", "DKIM",
                                           "Kein domainbezogener DKIM-Selektor in der erfassten Website dokumentiert.", source: home.source))
        } else {
            for selector in selectors.prefix(2) {
                let key = await lookup(selector, "TXT", http)
                result.mail += mailRows("DKIM · " + selector, key, prefix: "v=dkim1", alternative: "p=")
            }
        }
        for record in mx.records {
            let lower = record.data.lowercased()
            let providers = [
                ("google.com.", "Google Workspace"), ("googlemail.com.", "Google Workspace"),
                (".outlook.com.", "Microsoft 365"), ("protection.outlook.com.", "Microsoft 365"),
                ("protonmail.ch.", "Proton Mail"), ("zoho.eu.", "Zoho Mail"),
                ("zoho.com.", "Zoho Mail"), ("fastmail.com.", "Fastmail"),
                ("icloud.com.", "iCloud Mail"), ("messagingengine.com.", "Fastmail"),
                ("mailbox.org.", "mailbox.org"), ("google.com", "Google Workspace")
            ]
            if let value = providers.first(where: { lower.hasSuffix($0.0) })?.1,
               !result.rows.contains(where: { $0.title == "E-Mail-Anbieter" && $0.value == value }) {
                result.rows.append(Finding(group: "Anbieter", title: "E-Mail-Anbieter", value: value,
                                           source: mx.source, confidence: .probable, detail: record.data))
            }
        }
        let edge = [
            ("cf-ray", "Cloudflare"), ("x-vercel-id", "Vercel"), ("x-amz-cf-id", "Amazon CloudFront"),
            ("x-nf-request-id", "Netlify"), ("x-akamai-transformed", "Akamai")
        ]
        for (header, provider) in edge where home.http.headers[header] != nil {
            result.rows.append(Finding(group: "Anbieter", title: "CDN, Hosting-Plattform oder Reverse Proxy",
                                       value: provider, source: home.http.source, confidence: .probable, detail: header))
        }
        if let cert = home.http.certificate {
            let pairs: [(String, String?)] = [
                ("Zertifikat", cert.subject), ("Aussteller", cert.issuer),
                ("Gültig ab", cert.validFrom?.formatted(date: .abbreviated, time: .omitted)),
                ("Gültig bis", cert.validTo?.formatted(date: .abbreviated, time: .omitted))
            ]
            for (title, value) in pairs {
                if let value {
                    result.rows.append(Finding(group: "TLS", title: title, value: value, source: home.http.source))
                }
            }
        }
        let ip = (records[0].records + records[1].records).first?.data
        async let network = routing(ip: ip, http: http)
        async let registration = rdap(domain: domain, http: http)
        async let certificates = transparency(domain: domain, http: http)
        result.rows += await network + registration + certificates
        return result
    }

    private static func lookup(_ name: String, _ type: String, _ http: HTTP) async -> Lookup {
        let url = endpoint("https://dns.google/resolve", ["name": name, "type": type])
        var source = Source(name: "Google Public DNS", url: url)
        do {
            let response = try await http.fetch(url, maxBytes: 120_000, timeout: 7)
            source.retrievedAt = response.date
            let dns = try response.json(DNS.self)
            let error = dns.Status == 0 ? nil : "DNS-Status \(dns.Status)"
            return Lookup(type: type, source: source, records: (dns.Answer ?? []).filter { $0.type == types[type] },
                          authority: dns.Authority ?? [], error: error)
        } catch { return Lookup(type: type, source: source, records: [], authority: [], error: error.localizedDescription) }
    }

    private static func mailRows(_ title: String, _ lookup: Lookup, prefix: String, alternative: String? = nil) -> [Finding] {
        let matching = lookup.records.compactMap { record -> String? in
            let data = record.data.replacingOccurrences(of: #""\s+""#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            return data.lowercased().hasPrefix(prefix) || (alternative.map { data.lowercased().hasPrefix($0) } ?? false) ? data : nil
        }
        if matching.isEmpty {
            return [unavailable("E-Mail-Sicherheit", title, lookup.error ?? "Kein passender TXT-Record beobachtet", source: lookup.source)]
        }
        return matching.map {
            Finding(group: "E-Mail-Sicherheit", title: title, value: $0, source: lookup.source,
                    confidence: matching.count > 1 ? .conflicting : .confirmed)
        }
    }

    private static func documentedSelectors(_ home: HTMLPage, domain: String) -> [String] {
        let dot = NSRegularExpression.escapedPattern(for: domain)
        let pattern = #"\b[a-zA-Z0-9_-]+\._domainkey\."# + dot + #"\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let text = home.http.text
        return Array(Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]).lowercased() }
        })).sorted()
    }

    private struct Network: Decodable {
        struct Data: Decodable { let asns: [Int]?; let prefix: String? }
        let data: Data
    }

    private struct ASN: Decodable {
        struct Data: Decodable { let holder: String? }
        let data: Data
    }

    private static func routing(ip: String?, http: HTTP) async -> [Finding] {
        guard let ip else { return [unavailable("Routing", "ASN", "Keine IP-Adresse für die Zuordnung verfügbar.")] }
        let url = endpoint("https://stat.ripe.net/data/network-info/data.json", ["resource": ip])
        let source = Source(name: "RIPEstat", url: url)
        do {
            let response = try await http.fetch(url, maxBytes: 120_000, timeout: 7)
            let data = try response.json(Network.self).data
            let asns = data.asns ?? []
            var rows = asns.prefix(4).map {
                Finding(group: "Routing", title: "ASN", value: "AS\($0)", source: source,
                        detail: "\(ip) · \(data.prefix ?? "Präfix unbekannt")")
            }
            if let number = asns.first {
                let orgURL = endpoint("https://stat.ripe.net/data/as-overview/data.json", ["resource": "AS\(number)"])
                if let owner = try? await http.fetch(orgURL, maxBytes: 120_000, timeout: 7).json(ASN.self).data.holder {
                    rows.append(Finding(group: "Routing", title: "Netzbetreiber", value: owner,
                                        source: Source(name: "RIPEstat", url: orgURL),
                                        detail: "Betreiber des beobachteten Netzes. Kann ein vorgeschalteter Anbieter sein."))
                }
            }
            return rows.isEmpty ? [unavailable("Routing", "ASN", "Keine Zuordnung in RIPEstat", source: source)] : rows
        } catch { return [unavailable("Routing", "ASN", error.localizedDescription, source: source)] }
    }

    private struct Bootstrap: Decodable { let services: [[[String]]] }
    private struct Domain: Decodable {
        struct Event: Decodable { let eventAction: String; let eventDate: String? }
        struct Entity: Decodable {
            let handle: String?
            let roles: [String]?
            let name: String?
            enum CodingKeys: String, CodingKey { case handle, roles, vcardArray }
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                handle = try fields.decodeIfPresent(String.self, forKey: .handle)
                roles = try fields.decodeIfPresent([String].self, forKey: .roles)
                var vcard = try? fields.nestedUnkeyedContainer(forKey: .vcardArray)
                _ = try? vcard?.decode(String.self)
                var rows = try? vcard?.nestedUnkeyedContainer()
                var value: String?
                while let atEnd = rows?.isAtEnd, !atEnd, var property = try? rows?.nestedUnkeyedContainer() {
                    let key = try? property.decode(String.self)
                    if key == "fn" || key == "org" {
                        _ = try? property.decode([String: String].self)
                        _ = try? property.decode(String.self)
                        if let name = try? property.decode(String.self) { value = name; break }
                    }
                }
                name = value
            }
        }
        let ldhName: String?
        let events: [Event]?
        let status: [String]?
        let entities: [Entity]?
    }

    private static func rdap(domain: String, http: HTTP) async -> [Finding] {
        let bootstrap = URL(string: "https://data.iana.org/rdap/dns.json")!
        var source = Source(name: "IANA RDAP-Bootstrap", url: bootstrap)
        do {
            let registry = try await http.fetch(bootstrap, maxBytes: 700_000, timeout: 7).json(Bootstrap.self)
            let labels = domain.split(separator: ".").map(String.init)
            guard labels.count >= 2, let tld = labels.last,
                  let service = registry.services.first(where: { $0.count == 2 && $0[0].contains(tld) })?[1]
                      .compactMap({ URL(string: $0) }).first(where: { $0.scheme == "https" }) else {
                return [unavailable("RDAP", "Domainregistrierung", "Kein HTTPS-RDAP-Dienst für diese Domainendung im IANA-Verzeichnis.", source: source)]
            }
            for removed in 0..<min(3, labels.count - 1) {
                let candidate = labels.dropFirst(removed).joined(separator: ".")
                let url = service.appending(path: "domain").appending(path: candidate)
                source = Source(name: "RDAP-Register", url: url)
                let response = try await http.fetch(url, maxBytes: 350_000, timeout: 7)
                if response.status == 404 && removed + 1 < min(3, labels.count - 1) { continue }
                let object = try response.json(Domain.self)
                source.retrievedAt = response.date
                var rows = [Finding(group: "RDAP", title: "Registrierte Domain", value: object.ldhName ?? candidate, source: source)]
                let titles = ["registration": "Registrierung", "expiration": "Ablauf", "last changed": "Letzte Änderung"]
                rows += (object.events ?? []).compactMap { event in
                    guard let date = event.eventDate, let title = titles[event.eventAction] else { return nil }
                    return Finding(group: "RDAP", title: title, value: date, source: source)
                }
                for entity in object.entities ?? [] where entity.roles?.contains("registrar") == true {
                    if let value = entity.name ?? entity.handle {
                        rows.append(Finding(group: "RDAP", title: "Registrar", value: value, source: source))
                    }
                }
                if let status = object.status, !status.isEmpty {
                    rows.append(Finding(group: "RDAP", title: "Status", value: status.joined(separator: ", "), source: source))
                }
                return rows
            }
        } catch { return [unavailable("RDAP", "Domainregistrierung", error.localizedDescription, source: source)] }
        return [unavailable("RDAP", "Domainregistrierung", "Kein Eintrag im abgefragten Register", source: source)]
    }

    private struct CT: Decodable { let name_value: String }
    private static func transparency(domain: String, http: HTTP) async -> [Finding] {
        let url = endpoint("https://crt.sh/", ["q": "%." + domain, "output": "json"])
        let source = Source(name: "crt.sh · Certificate Transparency", url: url)
        do {
            let data = try await http.fetch(url, maxBytes: 950_000, timeout: 8).json([CT].self)
            let names = Set(data.flatMap { $0.name_value.lowercased().split(whereSeparator: \.isNewline).map(String.init) }
                .filter { $0.hasSuffix("." + domain) && !$0.hasPrefix("*.") }).sorted()
            return names.isEmpty ? [unavailable("Certificate Transparency", "Subdomains", "Keine konkreten Namen im Ergebnis.", source: source)]
                : names.prefix(50).map {
                    Finding(group: "Certificate Transparency", title: "Subdomain", value: $0, source: source,
                            detail: "Eintrag im Zertifikatstransparenz-Log. Aktuelle Erreichbarkeit ungeprüft.")
                }
        } catch { return [unavailable("Certificate Transparency", "Subdomains", error.localizedDescription, source: source)] }
    }
}
