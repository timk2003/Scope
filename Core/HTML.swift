import Foundation
import CLibXML

struct Element: Sendable {
    let tag: String
    let attributes: [String: String]
    let text: String
    var isContent = false
    var heading: String? = nil
    var section: String? = nil
    subscript(_ name: String) -> String? { attributes[name] }
}

struct SiteLink: Hashable, Sendable {
    let url: URL
    let label: String
    var heading: String? = nil
    var section: String? = nil
    var isContent = false
}

struct ContentBlock: Sendable {
    let tag: String
    let text: String
    let language: String?
    let inMain: Bool
}

struct HTMLPage: Sendable {
    let http: HTTPPage
    var elements: [Element] = []
    var paragraphs: [String] = []
    private var blocks: [ContentBlock] = []
    private(set) var pricingBlocks: [ContentBlock] = []
    private let role: PageRole
    var visibleText = ""
    var base: URL
    var links: [SiteLink] = []

    init(_ http: HTTPPage) {
        self.http = http
        role = pageRole(http.url)
        base = http.url
        let text = http.text
        let flags = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue
            | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        let document = text.withCString {
            htmlReadMemory($0, Int32(text.utf8.count), nil, "UTF-8", Int32(flags))
        }
        guard let document else { return }
        defer { xmlFreeDoc(document) }
        collect(xmlDocGetRootElement(document), visible: false, excluded: false, inMain: false, language: nil)
        if let href = first("base")?["href"], let url = resolve(href) { base = url }
        links = all("a").compactMap { element in
            guard let href = element["href"], let url = resolve(href) else { return nil }
            return SiteLink(url: url, label: element.text, heading: element.heading, section: element.section, isContent: element.isContent)
        }
    }

    var contentBlocks: [ContentBlock] {
        let main = blocks.filter(\.inMain)
        return main.isEmpty ? blocks : main
    }

    var contentLinks: [SiteLink] { links.filter(\.isContent) }

    private mutating func collect(_ start: xmlNodePtr?, visible: Bool, excluded: Bool, inMain: Bool, language: String?) {
        var item = start
        while let node = item {
            let value = node.pointee
            item = value.next
            if value.type == XML_TEXT_NODE, visible, let content = value.content {
                visibleText += " " + String(cString: content)
            }
            guard value.type == XML_ELEMENT_NODE, let name = value.name else { continue }
            let tag = String(cString: name)
            let saved = Self.capturedTags.contains(tag)
            let role = Self.attribute(node, "role")?.lowercased()
            let main = inMain || tag == "main" || role == "main"
            let ignore = excluded || Self.isBoilerplate(node, tag: tag, role: role, inMain: main)
            let lang = Self.attribute(node, "lang") ?? language
            if saved {
                var attributes: [String: String] = [:]
                var attribute = value.properties
                while let current = attribute {
                    if let key = current.pointee.name,
                       let content = xmlNodeListGetString(value.doc, current.pointee.children, 1) {
                        attributes[String(cString: key)] = String(cString: content)
                        scope_xml_free(content)
                    }
                    attribute = current.pointee.next
                }
                var text = ""
                var lines: [String] = []
                if Self.contentTags.contains(tag), let content = xmlNodeGetContent(node) {
                    let raw = String(cString: content)
                    if tag == "script" || tag == "style" { text = raw }
                    else if visible, Self.paragraphTags.contains(tag) {
                        lines = Self.rendered(value.children).split(whereSeparator: \.isNewline).map { String($0).cleaned }.filter { !$0.isEmpty }
                        text = lines.joined(separator: " ")
                    } else { text = raw.cleaned }
                    scope_xml_free(content)
                }
                let bodyContent = visible && !ignore
                var heading = tag == "a" && bodyContent ? Self.linkHeading(value.children) : nil
                var section: String?
                if tag == "a", bodyContent, self.role == .partners, attributes["href"]?.hasPrefix("http") == true {
                    let context = Self.linkContext(node)
                    heading = heading ?? context.heading
                    section = context.section
                }
                elements.append(Element(tag: tag, attributes: attributes, text: text, isContent: bodyContent, heading: heading, section: section))
                paragraphs.append(contentsOf: lines)
                if bodyContent, !lines.isEmpty {
                    let editorial = Self.rendered(value.children, editorial: true, inMain: main)
                    if !lines.isEmpty, !editorial.cleaned.isEmpty {
                        let block = ContentBlock(tag: tag, text: editorial.cleaned, language: lang, inMain: main)
                        blocks.append(block)
                        if pricingBlocks.count < 250, self.role == .pricing { pricingBlocks.append(block) }
                    }
                }
            }
            if tag == "div", visible, !ignore, pricingBlocks.count < 250, self.role == .pricing,
               let fragment = Self.inlinePriceText(value.children) {
                pricingBlocks.append(ContentBlock(tag: "inline-price", text: fragment, language: lang, inMain: main))
            }
            if !Self.hiddenTags.contains(tag) {
                collect(value.children, visible: visible || tag == "body", excluded: ignore, inMain: main, language: lang)
            }
        }
    }

    private static func inlinePriceText(_ first: xmlNodePtr?) -> String? {
        var node = first
        var fragments: [String] = []
        while let current = node {
            node = current.pointee.next
            guard current.pointee.type == XML_ELEMENT_NODE, let name = current.pointee.name else { continue }
            guard ["span", "strong", "small", "b"].contains(String(cString: name)), fragments.count < 4,
                  let raw = xmlNodeGetContent(current) else { return nil }
            let text = String(cString: raw).cleaned
            scope_xml_free(raw)
            guard text.count <= 90 else { return nil }
            fragments.append(text)
        }
        let text = fragments.joined(separator: " ")
        guard !text.isEmpty, capture(#"(?:[€$£]|\b(?:USD|EUR|GBP|CAD|CHF)\b)\s*\d|\d\s*(?:[€$£]|\b(?:USD|EUR|GBP|CAD|CHF)\b)"#,
                                     in: text, group: 0) != nil else { return nil }
        return text
    }

    private static func attribute(_ node: xmlNodePtr, _ key: String) -> String? {
        let raw = key.withCString { xmlGetProp(node, UnsafeRawPointer($0).assumingMemoryBound(to: xmlChar.self)) }
        guard let raw else { return nil }
        defer { scope_xml_free(raw) }
        return String(cString: raw)
    }

    private static func isBoilerplate(_ node: xmlNodePtr, tag: String, role: String?, inMain: Bool) -> Bool {
        if chromeTags.contains(tag) || (tag == "header" && !inMain) || chromeRoles.contains(role ?? "") { return true }
        if attribute(node, "hidden") != nil || attribute(node, "aria-hidden")?.lowercased() == "true" { return true }
        let labels = [attribute(node, "id"), attribute(node, "class")].compactMap { $0 }.joined(separator: " ").lowercased()
        return chromeNames.firstMatch(in: labels, range: NSRange(labels.startIndex..., in: labels)) != nil
    }

    private static func linkHeading(_ start: xmlNodePtr?) -> String? {
        var item = start
        while let node = item {
            let value = node.pointee
            item = value.next
            guard value.type == XML_ELEMENT_NODE, let name = value.name else { continue }
            if ["h2", "h3", "h4"].contains(String(cString: name)), let content = xmlNodeGetContent(node) {
                defer { scope_xml_free(content) }
                let text = String(cString: content).cleaned
                if !text.isEmpty { return text }
            }
            if let heading = linkHeading(value.children) { return heading }
        }
        return nil
    }

    private static func linkContext(_ anchor: xmlNodePtr) -> (heading: String?, section: String?) {
        var parent = anchor.pointee.parent
        var heading: String?
        for _ in 0..<8 {
            guard let node = parent, let name = node.pointee.name else { break }
            let tag = String(cString: name)
            if ["section", "main", "body"].contains(tag) {
                let section = headings(node.pointee.children, tags: ["h2"], limit: 1).first
                return (heading, section)
            }
            if heading == nil {
                let labels = headings(node.pointee.children, tags: ["h3", "h4"], limit: 2)
                if labels.count == 1 { heading = labels.first }
                if labels.count > 1 { return (nil, nil) }
            }
            parent = node.pointee.parent
        }
        return (heading, nil)
    }

    private static func headings(_ start: xmlNodePtr?, tags: Set<String>, limit: Int) -> [String] {
        var node = start
        var output: [String] = []
        while let current = node, output.count < limit {
            let item = current.pointee
            node = item.next
            guard item.type == XML_ELEMENT_NODE, let name = item.name else { continue }
            let tag = String(cString: name)
            if tags.contains(tag), let content = xmlNodeGetContent(current) {
                let text = String(cString: content).cleaned
                scope_xml_free(content)
                if !text.isEmpty { output.append(text) }
            } else if !hiddenTags.contains(tag) {
                output += headings(item.children, tags: tags, limit: limit - output.count)
            }
        }
        return output
    }

    private static func rendered(_ start: xmlNodePtr?, editorial: Bool = false, inMain: Bool = false) -> String {
        var item = start
        var output = ""
        while let node = item {
            let value = node.pointee
            item = value.next
            if value.type == XML_TEXT_NODE || value.type == XML_CDATA_SECTION_NODE {
                if let content = value.content { output += String(cString: content) }
            } else if let name = value.name {
                let tag = String(cString: name)
                if tag == "br" { output += "\n" }
                else if !hiddenTags.contains(tag), !editorial || (
                    attribute(node, "data-cfemail") == nil && !isBoilerplate(node, tag: tag, role: attribute(node, "role"), inMain: inMain)
                    && attribute(node, "href")?.contains("/cdn-cgi/l/email-protection") != true
                ) { output += rendered(value.children, editorial: editorial, inMain: inMain) }
            }
        }
        return output
    }

    private static let chromeTags: Set<String> = ["nav", "footer", "aside", "form", "dialog", "button"]
    private static let chromeRoles: Set<String> = ["banner", "navigation", "contentinfo", "complementary", "dialog", "menu", "menubar"]
    private static let chromeNames = try! NSRegularExpression(
        pattern: #"(?:^|\s)(?:(?:site-|global-|page-)?(?:footer|navbar|navigation|breadcrumb|breadcrumbs|cookie-banner|cookie-consent|consent-banner|skip-link|mobile-menu|site-header)(?:[-_][a-z]+)?|__cf_email__)(?:\s|$)"#
    )
    private static let paragraphTags: Set<String> = ["p", "address", "li", "h1", "h2", "h3", "h4", "h5", "h6"]
    private static let contentTags = paragraphTags.union(["a", "title", "script", "style"])
    private static let capturedTags = contentTags.union(["meta", "link", "img", "html", "iframe", "base", "form", "input", "textarea", "select"])
    private static let hiddenTags: Set<String> = ["script", "style", "template", "noscript", "svg"]

    func all(_ tag: String) -> [Element] { elements.filter { $0.tag == tag } }
    func first(_ tag: String) -> Element? { elements.first { $0.tag == tag } }
    func meta(_ name: String) -> String? {
        all("meta").first { ($0["name"] ?? $0["property"])?.lowercased() == name.lowercased() }?["content"]
    }

    func resolve(_ raw: String) -> URL? {
        guard !raw.isEmpty, !raw.hasPrefix("#"), let url = URL(string: raw, relativeTo: base)?.absoluteURL,
              isWebURL(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        components.fragment = nil
        return components.url
    }

    var source: Source { Source(name: "Website", url: http.url, retrievedAt: http.date) }
    var title: String { first("title")?.text ?? "" }
    var resources: [String] {
        elements.filter { ["script", "link", "iframe"].contains($0.tag) }
            .compactMap { $0["src"] ?? $0["href"] }
    }

    var jsonLD: [[String: Any]] {
        func objects(_ node: Any, levels: Int) -> [[String: Any]] {
            guard levels > 0 else { return [] }
            if let array = node as? [Any] { return array.flatMap { objects($0, levels: levels - 1) } }
            guard let object = node as? [String: Any] else { return [] }
            return [object] + object.values.flatMap { objects($0, levels: levels - 1) }
        }
        return all("script").filter { $0["type"]?.lowercased() == "application/ld+json" }
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.text.utf8)) }
            .flatMap { objects($0, levels: 12) }
    }
}

struct Robots: Sendable {
    struct Rule: Sendable {
        let allow: Bool
        let pattern: String
    }
    let rules: [Rule]
    let sitemaps: [String]
    var blocked: Bool = false

    init(_ text: String) {
        var groups: [(agents: [String], rules: [Rule])] = []
        var agents: [String] = []
        var rules: [Rule] = []
        var maps: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let name = String(parts[0]).cleaned.lowercased()
            let value = String(parts[1]).cleaned
            switch name {
            case "user-agent":
                if !rules.isEmpty { groups.append((agents, rules)); agents = []; rules = [] }
                agents.append(value.lowercased())
            case "sitemap": if !value.isEmpty { maps.append(value) }
            case "allow", "disallow": rules.append(Rule(allow: name == "allow", pattern: value))
            default: break
            }
        }
        groups.append((agents, rules))
        let specific = groups.filter { $0.agents.contains("scope") }
        self.rules = (specific.isEmpty ? groups.filter { $0.agents.contains("*") } : specific).flatMap(\.rules)
        sitemaps = maps
    }

    func allows(_ url: URL) -> Bool {
        guard !blocked else { return false }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        let path = (components?.percentEncodedPath.isEmpty == false ? components?.percentEncodedPath : "/") ?? "/"
        let target = path + (components?.percentEncodedQuery.map { "?" + $0 } ?? "")
        let matches = rules.filter { rule in
            guard !rule.pattern.isEmpty else { return false }
            let absolute = rule.pattern.hasSuffix("$")
            let raw = absolute ? String(rule.pattern.dropLast()) : rule.pattern
            let pattern = raw.components(separatedBy: "*").map(NSRegularExpression.escapedPattern).joined(separator: ".*")
            return target.range(of: "^" + pattern + (absolute ? "$" : ""), options: .regularExpression) != nil
        }
        let best = matches.max {
            let lhs = $0.pattern.utf8.count
            let rhs = $1.pattern.utf8.count
            return lhs == rhs ? (!$0.allow && $1.allow) : lhs < rhs
        }
        return best?.allow ?? true
    }
}

final class Sitemap: NSObject, XMLParserDelegate {
    private var stack: [String] = []
    private var value = ""
    private(set) var locations: [String] = []
    private(set) var index = false

    init?(_ data: Data) {
        super.init()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse(), validRoot else { return nil }
    }

    private var validRoot = false
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        let local = name.split(separator: ":").last.map(String.init) ?? name
        if stack.isEmpty {
            index = local == "sitemapindex"
            validRoot = index || local == "urlset"
        }
        stack.append(local)
        if local == "loc" { value = "" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if stack.last == "loc", value.count < 8192 { value += string }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if stack.last == "loc", stack.count == 3, locations.count < 5000 { locations.append(value.cleaned) }
        if !stack.isEmpty { stack.removeLast() }
    }
}
