import Foundation

extension Verify {
    static func technologyCases(_ fingerprints: [Fingerprint]) throws {
        let home = URL(string: "https://tech.example")!
        func page(_ content: String, path: String = "/", headers: [String: String] = [:], transport: String? = nil) -> HTTPPage {
            HTTPPage(url: URL(string: path, relativeTo: home)!.absoluteURL, status: 200, headers: headers,
                     body: Data(content.utf8), truncated: false, seconds: 0.1, date: .now, redirects: [],
                     certificate: nil, transport: transport, encoding: "utf-8")
        }
        func results(_ content: String, headers: [String: String] = [:], transport: String? = nil,
                     assets: [HTTPPage] = [], dns: [Finding] = [], browser: BrowserOutcome = .disabled) -> [Finding] {
            TechnologyAnalyzer.analyze([HTMLPage(page(content, headers: headers, transport: transport))],
                                       fingerprints: fingerprints, assets: assets, dns: dns, browser: browser)
        }
        func require(_ condition: @autoclosure () -> Bool, _ label: String) throws {
            if !condition() { throw NSError(domain: "ScopeVerify", code: 9, userInfo: [NSLocalizedDescriptionKey: label]) }
            print("✓ \(label)")
        }

        let announced = results("""
        <html><head><meta property="og:title" content="Technology fixture"><script src="/_next/static/chunks/main-app-a9869442.js"></script></head>
        <body><svg class="lucide lucide-paw-print"></svg><img src="/photo.png" fetchpriority="high"></body></html>
        """, headers: ["alt-svc": #"h3=":443"; ma=86400"#, "server": "cloudflare"], transport: "h2 · TLS 1.3",
        assets: [
            page(#"window.next={version:"16.4.6",appDir:!0};t.useTransition=function(){return j.H.useTransition()},t.version="19.3.0-canary-1234bcde";window.MotionIsMounted=!0"#,
                 path: "/_next/static/chunks/main-app-a9869442.js", headers: ["content-type": "application/javascript"]),
            page("/*! tailwindcss v4.1.7 */ :root{font-family:Geist;} @layer theme,base,components,utilities;",
                 path: "/style.css", headers: ["content-type": "text/css"])
        ])
        let names = Set(announced.map(\.title))
        try require(["Next.js", "React", "Lucide", "Open Graph", "Priority Hints", "HTTP/3", "Cloudflare",
                     "Tailwind CSS", "Geist", "Framer Motion"].allSatisfy(names.contains), "FellAkte-Signalformen erkannt")
        try require(announced.first { $0.title == "Next.js" }?.technology?.versions == ["16.4.6"],
                    "Next.js-Vollversion stammt aus dem Bundle")
        try require(announced.first { $0.title == "React" }?.technology?.versions == ["19.3.0-canary-1234bcde"],
                    "React-Canary-Version stammt aus React-spezifischem Export")
        try require(!names.contains("Turbopack"), "Next.js und eine Bundler-Erwähnung implizieren kein Turbopack")
        try require(announced.first { $0.title == "HTTP/3" }?.value.contains("Angekündigt") == true,
                    "Alt-Svc ist nur eine Ankündigung trotz beobachtetem HTTP/2")
        let h3 = results("<html></html>", transport: "h3 · TLS 1.3")
        try require(h3.first { $0.title == "HTTP/3" }?.confidence == .confirmed, "HTTP/3 aus gemessenem Transport bestätigt")
        let subresource = BrowserSnapshot(dom: "", globals: [:], resources: [],
            timings: [BrowserTiming(url: "https://cdn.example/a.js", kind: "script", proto: "h3")], protocolName: "h2")
        let snapshotSource = Source(name: "WebKit", url: home)
        try require(!results("<html></html>", browser: .observed(subresource, snapshotSource)).contains { $0.title == "HTTP/3" },
                    "HTTP/3 eines Subrequests wird nicht dem Hauptdokument zugerechnet")
        let snapshot = BrowserSnapshot(dom: #"<meta property="og:title"><svg class="lucide lucide-paw-print">"#,
            globals: ["next.version": "16.4.6", "next.turbopack": "present", "umami.track": "present"],
            resources: [], timings: [], protocolName: "h3", styles: "/*! tailwindcss v4.2.1 */")
        let dynamic = results("<html></html>", browser: .observed(snapshot, snapshotSource))
        try require(["Next.js", "Turbopack", "Umami", "Lucide", "Open Graph", "HTTP/3", "Tailwind CSS"].allSatisfy(Set(dynamic.map(\.title)).contains),
                    "Browser-Snapshot erkennt freie Globals, DOM, CSS und Navigation")
        try require(dynamic.first { $0.title == "React" }?.technology?.versions.isEmpty == true
                    && dynamic.first { $0.title == "React" }?.technology?.inferred == true,
                    "Next.js leitet React ohne geschätzte Version ab")
        try require(dynamic.filter { $0.title == "Next.js" }.count == 1
                    && dynamic.first { $0.title == "Next.js" }?.technology?.categories.count == 2,
                    "Mehrfachkategorien behalten einen einzigen Technologiebefund")

        let conflict = results("<html></html>", assets: [
            page(#"/*! jQuery v3.6.1 */"#, path: "/a.js", headers: ["content-type": "application/javascript"]),
            page(#"/*! jQuery v3.7.1 */"#, path: "/b.js", headers: ["content-type": "application/javascript"])
        ])
        try require(conflict.first { $0.title == "jQuery" }?.technology?.versions == ["3.6.1", "3.7.1"],
                    "Konkurrierende Versionsbelege bleiben sichtbar")

        let wp = results(#"<meta name="generator" content="WordPress 6.8.2"><script src="/wp-content/plugins/woocommerce/assets/example.js"></script>"#,
                         headers: ["server": "nginx/1.26.3", "x-powered-by": "PHP/8.4.1"])
        try require(["WordPress", "WooCommerce", "nginx", "PHP"].allSatisfy(Set(wp.map(\.title)).contains),
                    "WordPress-/WooCommerce-Stichprobe mit Header-Versionen")
        let shop = results(#"<script src="https://cdn.shopify.com/shopifycloud/shopify/assets/storefront.js"></script>"#,
                           dns: [Finding(group: "DNS", title: "CNAME", value: "shop.example.myshopify.com.", source: snapshotSource)])
        try require(shop.first { $0.title == "Shopify" }?.technology?.evidence.contains { $0.method == "DNS CNAME" } == true,
                    "Shopify-Stack mit DNS-Korroboration")
        let vue = results(#"<script src="https://cdn.jsdelivr.net/npm/vue@3.5.13/dist/vue.global.prod.js"></script><div data-v-app></div>"#)
        try require(vue.first { $0.title == "Vue.js" }?.technology?.versions == ["3.5.13"], "Vue-Stichprobe mit genauer CDN-Version")
        let weak = results("<html><p>TURBOPACK_CLIENT_BUILD_MANIFEST</p></html>", headers: ["via": "varnish"])
        try require(!weak.contains { ["Fastly", "Turbopack", "Cloudflare"].contains($0.title) },
                    "Ein generischer Header und eine Build-Tool-Erwähnung ergeben keinen Befund")
        let onlyAsset = results("<html></html>", assets: [
            page(#"(globalThis["TURBOPACK"] || (globalThis["TURBOPACK"] = [])).push(["chunk.js"]);"#,
                 path: "/site.js", headers: ["content-type": "application/javascript"])
        ])
        try require(onlyAsset.contains { $0.title == "Turbopack" }, "Turbopack-Chunkregistrierung als direkter Bundle-Beleg")
        let retry = results(#"<script src="/_next/static/chunks/main-app-abc.js"></script>"#,
                            browser: .unavailable("Fixture-Timeout"))
        try require(retry.contains { $0.title == "Next.js" } && retry.contains { $0.title == "WebKit" && $0.confidence == .unavailable },
                    "Statische Treffer bleiben bei nicht verfügbarem WebKit erhalten")
        let exactApp = results("<html></html>", assets: [
            page(#"/*! jPlayer 2.9.4 for jQuery */"#, path: "/main.js", headers: ["content-type": "application/javascript"])
        ])
        try require(exactApp.first { $0.title == "jPlayer" }?.technology?.versions == ["2.9.4"], "Importierte RetireJS-Signatur wird ausgewertet")
        try require(!fingerprints.contains { $0.website == nil }, "Alle Technologieregeln führen eine offizielle Website")
    }
}
