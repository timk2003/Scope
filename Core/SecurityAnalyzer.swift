import Foundation

enum SecurityAnalyzer {
    static func analyze(_ page: HTMLPage, mail: [Finding]) -> [Finding] {
        let response = page.http
        let headers = response.headers
        let https = response.url.scheme == "https"
        var findings: [Finding] = [
            Finding(group: "Transport", title: "HTTPS", value: https ? "HTTPS am endgültigen Ziel" : "Antwort über HTTP",
                    source: response.source, detail: response.transport)
        ]
        if let certificate = response.certificate {
            let formatter = ISO8601DateFormatter()
            let values = [
                ("Zertifikat", certificate.subject),
                ("Aussteller", certificate.issuer),
                ("Gültig ab", certificate.validFrom.map(formatter.string)),
                ("Gültig bis", certificate.validTo.map(formatter.string)),
                ("Systemvertrauen", certificate.trusted ? "Vom System akzeptiert" : "Vom System abgelehnt")
            ]
            findings += values.map { title, value in
                guard let value, !value.isEmpty else {
                    return unavailable("Zertifikat", title, "Nicht aus der Verbindung auslesbar", source: response.source)
                }
                return Finding(group: "Zertifikat", title: title, value: value, source: response.source)
            }
        } else if https {
            findings.append(unavailable("Zertifikat", "Zertifikatsdetails", "Nicht aus der Verbindung auslesbar", source: response.source))
        }
        let keys = [
            "strict-transport-security", "content-security-policy", "content-security-policy-report-only",
            "x-content-type-options", "x-frame-options", "referrer-policy", "permissions-policy",
            "cross-origin-opener-policy", "cross-origin-embedder-policy", "cross-origin-resource-policy"
        ]
        for key in keys {
            let metaCSP = key == "content-security-policy" && headers[key] == nil
                ? page.all("meta").first { $0["http-equiv"]?.lowercased() == key }?["content"] : nil
            let value = headers[key] ?? metaCSP
            findings.append(Finding(group: "Security-Header", title: key,
                                    value: value ?? "Im beobachteten HTTP-Header nicht vorhanden", source: response.source,
                                    detail: metaCSP == nil ? nil : "CSP als HTML-Meta-Tag"))
        }
        let cookies = response.cookieAttributes()
        if cookies.isEmpty {
            findings.append(Finding(group: "Cookies", title: "Set-Cookie", value: "In der erfassten Antwort nicht vorhanden",
                                    source: response.source))
        }
        for cookie in cookies {
            let lower = cookie.attributes.map { $0.lowercased() }
            let selected = ["secure", "httponly"].map { key in
                "\(key == "secure" ? "Secure" : "HttpOnly") \(lower.contains(key) ? "✓" : "–")"
            }
            let sameSite = cookie.attributes.first { $0.lowercased().hasPrefix("samesite=") } ?? "SameSite –"
            findings.append(Finding(group: "Cookies", title: cookie.name,
                                    value: (selected + [sameSite]).joined(separator: " · "), source: response.source))
        }
        return findings + mail
    }
}
