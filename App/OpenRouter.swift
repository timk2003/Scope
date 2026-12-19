import Foundation
import Security
import SwiftUI

enum RouterError: LocalizedError {
    case keychain(OSStatus), missingKey, unknownModel, invalidResponse, rateLimit, unauthorized, server(Int), empty
    var errorDescription: String? {
        switch self {
        case .keychain(let status): SecCopyErrorMessageString(status, nil) as String? ?? L10n.format("Keychain-Fehler %@", String(status))
        case .missingKey: L10n.text("In den Einstellungen fehlt ein OpenRouter-API-Key.")
        case .unknownModel: L10n.text("Das gewählte Modell ist derzeit nicht verfügbar oder für die aktuelle Kosteneinstellung gesperrt.")
        case .invalidResponse: L10n.text("OpenRouter hat eine unerwartete Antwort geliefert.")
        case .rateLimit: L10n.text("OpenRouter meldet ein Anfragelimit. Versuche es später erneut oder wähle ein anderes Modell.")
        case .unauthorized: L10n.text("OpenRouter hat den API-Key abgelehnt.")
        case .server(let code): L10n.format("OpenRouter meldet HTTP %@. Prüfe Modellverfügbarkeit und Kontingent.", String(code))
        case .empty: L10n.text("Das Modell hat keinen Antworttext zurückgegeben.")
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
        }
    }

    var areas: [Area] {
        switch self {
        case .summary, .question: [.company, .research, .technology, .seo, .footprint]
        case .research: [.research, .company, .footprint]
        case .company, .model, .competition: [.company, .research]
        case .conflicts: [.company, .research, .technology]
        case .seo: [.seo, .technology]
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
    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Reply: Decodable {
                struct Part: Decodable { let text: String? }
                let content: String?
                enum CodingKeys: String, CodingKey { case content }

                init(from decoder: Decoder) throws {
                    let fields = try decoder.container(keyedBy: CodingKeys.self)
                    if let text = try? fields.decode(String.self, forKey: .content) { content = text }
                    else { content = (try? fields.decode([Part].self, forKey: .content))?.compactMap(\.text).joined(separator: "\n") }
                }
            }
            let message: Reply
        }
        let choices: [Choice]?
    }

    static func models() async throws -> [RouterModel] {
        let request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
        let data = try await load(request)
        let catalog: [RouterModel]
        do { catalog = try RouterCatalog.decode(data) }
        catch { throw RouterError.invalidResponse }
        return catalog.contains(where: { $0.id == RouterModel.freeRouter.id })
            ? catalog : [RouterModel.freeRouter] + catalog
    }

    static func answer(report: Report, comparison: Report?, task: RouterTask, question: String, model: String, paid: Bool) async throws -> Answer {
        guard let key = try RouterKey.read(), !key.isEmpty else { throw RouterError.missingKey }
        if model != RouterModel.freeRouter.id {
            guard try await models().contains(where: { $0.id == model && ($0.isFree || paid) }) else {
                throw RouterError.unknownModel
            }
        }
        var evidence: [Answer.Citation] = []
        var ids: [URL: String] = [:]
        var profiles: [String] = []
        for profile in [report] + (comparison.map { [$0] } ?? []) {
            var lines = ["Website: " + profile.host]
            let perModule = comparison == nil ? 11 : 6
            for area in task.areas {
                let allowed = profile.findings(area).filter { row in
                    row.confidence != .unavailable
                        && !["E-Mail", "Telefon", "Anschrift", "Umsatzsteuer-ID"].contains(row.title)
                        && row.group != "Linkprüfung"
                }
                let sorted = task == .conflicts ? allowed.sorted { $0.confidence == .conflicting && $1.confidence != .conflicting } : allowed
                for row in sorted.prefix(perModule) {
                    let direct = row.group == "Presse-Recherche" ? row.source?.url : (row.source?.url ?? row.link)
                    guard let direct, var parts = URLComponents(url: direct, resolvingAgainstBaseURL: false) else { continue }
                    parts.query = nil
                    parts.fragment = nil
                    guard let url = parts.url, isWebURL(url) else { continue }
                    let id = ids[url] ?? "S\(evidence.count + 1)"
                    if ids[url] == nil {
                        evidence.append(Answer.Citation(id: id, title: row.source?.name ?? row.title, url: url))
                        ids[url] = id
                    }
                    let sourceType = row.group == "Presse-Recherche" ? "Suchhinweis, Artikel ungeprüft" : row.group
                    lines.append("[\(id)] [\(area.rawValue) / \(sourceType) / \(row.confidence.rawValue)] \(row.title): \(row.value.prefix(310))")
                }
            }
            profiles.append(lines.joined(separator: "\n"))
        }
        let context = profiles.joined(separator: "\n\n")
        let messages = [
            Message(role: "system", content: L10n.text("openrouter.evidenceInstructions")),
            Message(role: "user", content: task.instructions + "\n" + String(question.prefix(1200)) + "\n\n"
                    + String(context.prefix(19_000)))
        ]
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(model: model, messages: messages, max_tokens: 1100))
        let data = try await load(request)
        guard let completion = try? JSONDecoder().decode(Completion.self, from: data) else { throw RouterError.invalidResponse }
        guard let content = completion.choices?.first?.message.content, !content.cleaned.isEmpty else { throw RouterError.empty }
        let cited = evidence.filter { content.contains("[\($0.id)]") }
        return Answer(text: content, citations: cited.isEmpty ? Array(evidence.prefix(8)) : cited)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 36
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw RouterError.invalidResponse }
        switch response.statusCode {
        case 200...299: return data
        case 401, 403: throw RouterError.unauthorized
        case 429: throw RouterError.rateLimit
        default: throw RouterError.server(response.statusCode)
        }
    }
}

struct RouterSettings: View {
    @AppStorage("router.model") private var model = "openrouter/free"
    @AppStorage("router.paid") private var paid = false
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [RouterModel] = [RouterModel.freeRouter]
    @State private var loading = false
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
                            Button("Entfernen") { store("") }.buttonStyle(WorkspaceNavigationStyle())
                                .font(.caption)
                        }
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
            error = nil
            if hasKey { Task { await refresh() } }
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
