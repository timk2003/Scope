import Foundation
import Security
import SwiftUI

enum RouterError: LocalizedError {
    case keychain(OSStatus), missingKey, unknownModel, invalidResponse, invalidCatalog, unauthorized
    case balance, restricted, unavailable, provider, rateLimit, server(Int), empty, outputLimit, filtered, noEvidence

    var errorDescription: String? {
        switch self {
        case .keychain(let status): SecCopyErrorMessageString(status, nil) as String? ?? L10n.format("Keychain-Fehler %@", String(status))
        case .missingKey: L10n.text("In den Einstellungen fehlt ein OpenRouter-API-Key.")
        case .unknownModel: L10n.text("Das gewählte Modell ist derzeit nicht verfügbar oder für die aktuelle Kosteneinstellung gesperrt.")
        case .invalidResponse: L10n.text("OpenRouter hat eine unerwartete Antwort geliefert.")
        case .invalidCatalog: L10n.text("OpenRouter hat keine lesbare Liste mit Chat-Modellen geliefert. Der Free Models Router bleibt auswählbar.")
        case .unauthorized: L10n.text("OpenRouter hat den API-Key abgelehnt.")
        case .balance: L10n.text("OpenRouter meldet ein Guthaben- oder Schlüssellimit (HTTP 402).")
        case .restricted: L10n.text("OpenRouter verweigert diese Anfrage (HTTP 403). Prüfe die Schlüssel- und Provider-Einstellungen.")
        case .unavailable: L10n.text("Für das Modell ist kein passender Provider verfügbar. Wähle ein anderes Modell oder den Free Models Router.")
        case .provider: L10n.text("Der Modellanbieter konnte die Anfrage nicht abschließen. Versuche es erneut oder wähle ein anderes Modell.")
        case .rateLimit: L10n.text("OpenRouter meldet ein Anfragelimit. Versuche es später erneut oder wähle ein anderes Modell.")
        case .server(let code): L10n.format("OpenRouter meldet HTTP %@. Prüfe Modellverfügbarkeit und Kontingent.", String(code))
        case .empty: L10n.text("Das Modell hat keinen Antworttext zurückgegeben.")
        case .outputLimit: L10n.text("Das Modell hat sein Antwortlimit erreicht, bevor es Text ausgab. Wähle ein anderes Modell.")
        case .filtered: L10n.text("Der Modellanbieter hat die Antwort gefiltert.")
        case .noEvidence: L10n.text("Für diese KI-Aufgabe sind keine öffentlichen Quellenbelege verfügbar.")
        }
    }

    static func http(_ status: Int) -> Self {
        switch status {
        case 401: .unauthorized
        case 402: .balance
        case 403: .restricted
        case 404, 503: .unavailable
        case 429: .rateLimit
        case 502: .provider
        default: .server(status)
        }
    }
}

enum RouterKey {
    private static let service = "de.scope.intelligence.OpenRouter"

    private static func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "api-key"]
    }

    static func read() throws -> String? {
        var request = query()
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw RouterError.keychain(status) }
        return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func write(_ key: String) throws {
        let request = query()
        if key.isEmpty {
            let status = SecItemDelete(request as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw RouterError.keychain(status) }
            return
        }
        let values = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(values) { _, rhs in rhs } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw RouterError.keychain(status) }
    }
}

enum RouterTask: String, CaseIterable, Identifiable {
    case summary = "Executive Summary"
    case research = "Quellenbasierte Recherche"
    case company = "Unternehmensprofil"
    case model = "Geschäftsmodell"
    case competition = "Wettbewerbsvergleich"
    case conflicts = "Widersprüche einordnen"
    case seo = "SEO & Technologien"
    case question = "Eigene Frage"
    case person = "Berufliches Porträt"
    case press = "Pressezusammenfassung"
    case strategy = "Strategische Einordnung"
    var id: String { rawValue }

    var instructions: String {
        switch self {
        case .research: L10n.text("Stelle die wichtigsten extern belegten Erkenntnisse zusammen. Ordne Übereinstimmungen, Widersprüche und unbelegte Selbstauskünfte ein. Welche konkreten Fragen bleiben offen?")
        case .summary: L10n.text("Erstelle eine kurze Executive Summary mit den wichtigsten belegbaren Erkenntnissen.")
        case .company: L10n.text("Fasse das Unternehmen, seine Tätigkeit und die belegten Eckdaten zusammen.")
        case .model: L10n.text("Analysiere Angebot, Zielgruppen und Erlösmodell. Kennzeichne Schlussfolgerungen.")
        case .competition: L10n.text("Vergleiche belegte Alternativen aus den Daten. Benenne fehlende Vergleichsdaten.")
        case .conflicts: L10n.text("Ordne widersprüchliche Angaben ein und nenne jeweils die unterschiedlichen Quellen.")
        case .seo: L10n.text("Interpretiere die SEO-Stichprobe und die Technologie-Signale.")
        case .question: L10n.text("Beantworte die Frage anhand der Belege.")
        case .person: L10n.text("Erstelle ein kurzes berufliches Porträt aus den Belegen. Trenne aktuelle Positionen von früheren Stationen und identifiziere keine weiteren Personen.")
        case .press: L10n.text("Fasse belegte Presseberichte zusammen. Trenne Berichte, Unternehmensmeldungen und unbestätigte Suchtreffer.")
        case .strategy: L10n.text("Leite vorsichtige strategische Fragen aus den Belegen ab. Kennzeichne Interpretationen als solche.")
        }
    }

    var areas: [Area] {
        switch self {
        case .summary, .question: [.company, .research, .technology, .seo, .footprint]
        case .research, .press: [.research, .company, .footprint]
        case .company, .model, .competition, .strategy: [.company, .research]
        case .conflicts: [.company, .research, .technology]
        case .seo: [.seo, .technology]
        case .person: []
        }
    }
}

enum Router {
    struct Answer: Sendable {
        struct Citation: Identifiable, Sendable {
            let id: String
            let title: String
            let url: URL
        }
        let text: String
        let citations: [Citation]
    }
    private struct Message: Codable { let role: String; let content: String }
    private struct Request: Encodable { let model: String; let messages: [Message]; let max_tokens: Int }
    private struct PublicEvidence: Encodable {
        let sourceID: String
        let company: String
        let category: String
        let label: String
        let value: String
        let basis: String
    }

    static func checkKey() async throws {
        guard let key = try RouterKey.read(), !key.isEmpty else { throw RouterError.missingKey }
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/key")!)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let data = try await load(request)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["data"] is [String: Any] else { throw RouterError.invalidResponse }
    }

    static func models() async throws -> [RouterModel] {
        let request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
        let data = try await load(request)
        let catalog: [RouterModel]
        do { catalog = try RouterCatalog.decode(data) }
        catch { throw RouterError.invalidCatalog }
        return catalog.contains(where: { $0.id == RouterModel.freeRouter.id })
            ? catalog : [RouterModel.freeRouter] + catalog
    }

    static func answer(report: Report, comparison: Report?, task: RouterTask, question: String, model: String, paid: Bool,
                       person: ProfessionalProfile? = nil) async throws -> Answer {
        guard let key = try RouterKey.read(), !key.isEmpty else { throw RouterError.missingKey }
        if model != RouterModel.freeRouter.id {
            guard try await models().contains(where: { $0.id == model && ($0.isFree || paid) }) else {
                throw RouterError.unknownModel
            }
        }
        var evidence: [Answer.Citation] = []
        var ids: [URL: String] = [:]
        var fields: [PublicEvidence] = []
        for profile in [report] + (comparison.map { [$0] } ?? []) {
            let perModule = comparison == nil ? 11 : 6
            let rows: [Finding]
            if let person {
                rows = person.evidence
            } else {
                let extra = profile.intelligence
                let base = task.areas.flatMap { area -> [Finding] in
                    let relevant = profile.findings(area).filter { $0.confidence != .unavailable && $0.group != "Linkprüfung"
                        && !["E-Mail", "Telefon", "Anschrift", "Umsatzsteuer-ID"].contains($0.title) }
                    let ordered = task == .conflicts ? relevant.sorted { $0.confidence == .conflicting && $1.confidence != .conflicting } : relevant
                    return Array(ordered.prefix(perModule))
                }
                let expansion: [Finding]
                switch task {
                case .competition, .strategy, .model, .summary, .question:
                    expansion = Array(extra?.offers.prefix(8).map(\.finding) ?? []) + Array(extra?.competitors.prefix(5) ?? [])
                        + Array(extra?.business.prefix(8) ?? []) + Array(extra?.marketing.prefix(6) ?? [])
                        + Array(extra?.finances.prefix(6) ?? []) + Array(extra?.relations.prefix(5) ?? [])
                case .seo: expansion = Array(extra?.platforms.prefix(10) ?? [])
                default: expansion = []
                }
                rows = expansion + base
            }
            for row in rows.prefix(comparison == nil ? 52 : 30) where row.confidence != .unavailable {
                guard let direct = row.source?.url ?? row.link,
                      var parts = URLComponents(url: direct, resolvingAgainstBaseURL: false) else { continue }
                parts.query = nil
                parts.fragment = nil
                guard let url = parts.url, isWebURL(url) else { continue }
                let id = ids[url] ?? "S\(evidence.count + 1)"
                if ids[url] == nil {
                    evidence.append(Answer.Citation(id: id, title: row.source?.name ?? row.title, url: url))
                    ids[url] = id
                }
                let category = row.group == "Presse-Recherche" ? "Suchhinweis, Artikel ungeprüft" : row.group
                fields.append(PublicEvidence(sourceID: id, company: String(profile.host.prefix(150)),
                                             category: String(category.prefix(100)),
                                             label: String(row.title.prefix(150)), value: String(row.value.prefix(260)),
                                             basis: [row.confidence.rawValue, row.origin?.rawValue].compactMap { $0 }.joined(separator: " · ")))
            }
        }
        guard !fields.isEmpty else { throw RouterError.noEvidence }
        let context = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
        let subject = person.map { "\n" + L10n.format("Person: %@", $0.name) } ?? ""
        let messages = [
            Message(role: "system", content: L10n.text("openrouter.evidenceInstructions")),
            Message(role: "user", content: task.instructions + subject + "\n" + String(question.prefix(1200))),
            Message(role: "user", content: context)
        ]
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(model: model, messages: messages, max_tokens: 1900))
        let data = try await load(request)
        guard let reply = try? JSONDecoder().decode(RouterReply.self, from: data) else { throw RouterError.invalidResponse }
        if let error = reply.providerError { throw error.status.map(RouterError.http) ?? RouterError.provider }
        guard let content = reply.text else {
            switch reply.reason {
            case "error": throw RouterError.provider
            case "length": throw RouterError.outputLimit
            case "content_filter": throw RouterError.filtered
            default: throw RouterError.empty
            }
        }
        let cited = evidence.filter { content.contains("[\($0.id)]") }
        return Answer(text: content, citations: cited)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 40
        config.timeoutIntervalForResource = 62
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw RouterError.invalidResponse }
        guard (200...299).contains(response.statusCode) else { throw RouterError.http(response.statusCode) }
        return data
    }
}

struct RouterSettings: View {
    @AppStorage("router.model") private var model = "openrouter/free"
    @AppStorage("router.paid") private var paid = false
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [RouterModel] = [RouterModel.freeRouter]
    @State private var loading = false
    @State private var checkingKey = false
    @State private var validKey = false
    @State private var error: String?

    private var available: [RouterModel] { models.filter { $0.isFree || paid } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("OpenRouter").font(.system(size: 28, weight: .semibold)).tracking(-0.75)
                VStack(alignment: .leading, spacing: 9) {
                    WorkspaceGroupLabel(title: "API-Key")
                    HStack(spacing: 8) {
                        SecureField(L10n.text(hasKey ? "Neuen API-Key eingeben" : "API-Key"), text: $key)
                            .textFieldStyle(.plain).padding(.horizontal, 10).scopeField()
                            .accessibilityLabel("OpenRouter API-Key")
                        Button("Speichern") { store(key.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            .buttonStyle(ScopeControlStyle(primary: true))
                            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if hasKey {
                        HStack {
                            Label("In der Keychain gespeichert", systemImage: "checkmark.circle")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("API-Key prüfen") { Task { await checkKey() } }
                                .buttonStyle(ScopeControlStyle(height: 28)).disabled(checkingKey)
                            Button("Entfernen") { store("") }.buttonStyle(WorkspaceNavigationStyle())
                                .font(.caption)
                        }
                    }
                    if checkingKey { ProgressView().controlSize(.small) }
                    if validKey {
                        Label("OpenRouter hat den API-Key bestätigt.", systemImage: "checkmark.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(13).scopeCard()

                VStack(alignment: .leading, spacing: 11) {
                    ScopeSelect(label: "Bevorzugtes Modell", options: available.map {
                        ScopeOption(id: $0.id, title: $0.name, detail: $0.isFree ? nil : L10n.text("Kostenpflichtig"))
                    }, selection: $model)
                    Toggle("Kostenpflichtige Modelle anzeigen und zulassen", isOn: $paid)
                        .toggleStyle(.switch).font(.caption)
                        .onChange(of: paid) { _, value in
                            if !value && !available.contains(where: { $0.id == model }) { model = "openrouter/free" }
                        }
                    HStack {
                        Button("Modelle aktualisieren") { Task { await refresh() } }
                            .buttonStyle(ScopeControlStyle(height: 31)).disabled(loading)
                        if loading { ProgressView().controlSize(.small) }
                    }
                }
                .padding(13).scopeCard()
                if let error {
                    Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red)
                }
            }
            .padding(23)
        }
        .task {
            do { hasKey = try RouterKey.read() != nil }
            catch { self.error = error.localizedDescription }
            if hasKey { await refresh() }
        }
    }

    private func store(_ value: String) {
        do {
            try RouterKey.write(value)
            hasKey = !value.isEmpty
            key = ""
            validKey = false
            error = nil
            if hasKey { Task { await refresh() } }
        } catch { self.error = error.localizedDescription }
    }

    private func checkKey() async {
        checkingKey = true
        validKey = false
        defer { checkingKey = false }
        do {
            try await Router.checkKey()
            validKey = true
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func refresh() async {
        loading = true
        defer { loading = false }
        do {
            models = try await Router.models()
            if !available.contains(where: { $0.id == model }) { model = RouterModel.freeRouter.id }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
