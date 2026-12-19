import Foundation
import CoreFoundation

struct RouterModel: Identifiable, Sendable {
    let id: String
    let name: String
    let isFree: Bool

    static let freeRouter = Self(id: "openrouter/free", name: "OpenRouter: Free Models Router", isFree: true)
}

enum RouterCatalog {
    private static let charges = [
        "prompt", "completion", "request", "image", "audio", "video",
        "web_search", "internal_reasoning", "input_cache_read", "input_cache_write",
        "input_audio_cache", "image_output"
    ]

    static func decode(_ data: Data) throws -> [RouterModel] {
        let json = try JSONSerialization.jsonObject(with: data)
        guard let container = json as? [String: Any], let entries = container["data"] as? [Any] else {
            throw AnalysisError.invalidResponse
        }
        var seen: Set<String> = []
        let models = entries.compactMap { entry -> RouterModel? in
            guard let object = entry as? [String: Any], let id = object["id"] as? String,
                  id.contains("/"), !id.contains(where: \.isWhitespace) else { return nil }
            if let endpoints = object["endpoints"] as? [String],
               !endpoints.contains(where: { $0.hasSuffix("/chat/completions") }) { return nil }
            if let architecture = object["architecture"] as? [String: Any] {
                for key in ["input_modalities", "output_modalities"] {
                    if let modes = architecture[key] as? [String], !modes.contains("text") { return nil }
                }
            }
            guard let pricing = object["pricing"] as? [String: Any],
                  price(pricing["prompt"]) != nil, price(pricing["completion"]) != nil,
                  seen.insert(id).inserted else { return nil }
            let name = (object["name"] as? String)?.cleaned ?? ""
            return RouterModel(id: id, name: name.isEmpty ? id : name, isFree: zero(pricing))
        }
        guard !models.isEmpty else { throw AnalysisError.invalidResponse }
        return models.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func price(_ value: Any?) -> Decimal? {
        if let string = value as? String {
            guard string.range(of: #"^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$"#, options: .regularExpression) != nil else { return nil }
            return Decimal(string: string, locale: Locale(identifier: "en_US_POSIX"))
        }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { return number.decimalValue }
        return nil
    }

    private static func zero(_ pricing: [String: Any]) -> Bool {
        guard price(pricing["prompt"]) == 0, price(pricing["completion"]) == 0 else { return false }
        let baseFree = charges.allSatisfy { key in pricing[key].map { price($0) == 0 } ?? true }
        guard baseFree else { return false }
        if let rawOverrides = pricing["overrides"], !(rawOverrides is NSNull) {
            guard let overrides = rawOverrides as? [[String: Any]] else { return false }
            return overrides.allSatisfy { override in
                charges.allSatisfy { key in override[key].map { price($0) == 0 } ?? true }
            }
        }
        return true
    }
}
