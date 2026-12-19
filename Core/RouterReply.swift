import Foundation

struct RouterReply: Decodable, Sendable {
    struct ProviderError: Decodable, Sendable {
        let status: Int?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            status = (try? fields.decode(Int.self, forKey: .code))
                ?? (try? fields.decode(String.self, forKey: .code)).flatMap(Int.init)
        }
        private enum CodingKeys: String, CodingKey { case code }
    }

    struct Choice: Decodable, Sendable {
        struct Message: Decodable, Sendable {
            private struct Part: Decodable { let text: String? }
            let content: String?

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                if let text = try? fields.decode(String.self, forKey: .content) { content = text }
                else { content = (try? fields.decode([Part].self, forKey: .content))?.compactMap(\.text).joined(separator: "\n") }
            }
            private enum CodingKeys: String, CodingKey { case content }
        }
        let message: Message?
        let finish_reason: String?
        let error: ProviderError?
    }

    let choices: [Choice]?
    let error: ProviderError?
    var providerError: ProviderError? { error ?? choices?.compactMap(\.error).first }
    var text: String? { choices?.compactMap { choice in
        guard choice.finish_reason != "error", choice.error == nil,
              let content = choice.message?.content, !content.cleaned.isEmpty else { return nil }
        return content
    }.first }
    var reason: String? { choices?.compactMap(\.finish_reason).first }
}
