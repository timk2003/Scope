import Foundation
import SwiftData

@Model
final class SavedAnalysis {
    @Attribute(.unique) var id: UUID
    var date: Date
    var host: String
    var name: String
    var isSaved = false
    var isFavorite = false
    @Attribute(.externalStorage) var payload: Data

    init(report: Report) throws {
        id = report.id
        date = report.createdAt
        host = report.host
        name = report.name
        payload = try JSONEncoder().encode(report)
    }

    func report() throws -> Report { try JSONDecoder().decode(Report.self, from: payload) }
}
