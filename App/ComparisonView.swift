import SwiftUI

struct ComparisonView: View {
    private struct Row: Identifiable {
        let id: String
        let first: String
        let second: String
    }

    let records: [SavedAnalysis]
    @Environment(\.dismiss) private var dismiss
    @State private var left: UUID?
    @State private var right: UUID?
    @State private var first: Report?
    @State private var second: Report?
    @State private var error: String?
    @State private var compareWithAI = false

    init(records: [SavedAnalysis], first: UUID?) {
        self.records = records
        let initial = first ?? records.first?.id
        _left = State(initialValue: initial)
        _right = State(initialValue: records.first { $0.id != initial }?.id)
    }

    private var rows: [Row] {
        guard let first, let second else { return [] }
        var result = [
            Row(id: "Unternehmen", first: first.name, second: second.name),
            Row(id: "HTML-Seiten der Stichprobe", first: count(first, .seo, "Status"), second: count(second, .seo, "Status")),
            Row(id: "Profil-Verweise", first: count(first, .footprint), second: count(second, .footprint)),
            Row(id: "SEO-Hinweise", first: count(first, .seo, nil, group: "SEO-Hinweise"), second: count(second, .seo, nil, group: "SEO-Hinweise"))
        ]
        for (area, fields) in [(Area.company, ["Branche", "Rechtsform", "Gründungsjahr", "Unternehmenssitz", "Geschäftsmodell"]),
                               (.infrastructure, ["ASN", "Netzbetreiber", "E-Mail-Anbieter"]),
                               (.security, ["HTTPS", "strict-transport-security"])] {
            for field in fields {
                result.append(Row(id: field, first: value(first, area, field), second: value(second, area, field)))
            }
        }
        let a = Set(first.findings(.technology).filter { $0.confidence != .unavailable }.map(\.title))
        let b = Set(second.findings(.technology).filter { $0.confidence != .unavailable }.map(\.title))
        let shared = list(a.intersection(b))
        result.append(Row(id: "Gemeinsame Technologien", first: shared, second: shared))
        result.append(Row(id: "Nur in dieser Analyse erkannt", first: list(a.subtracting(b)), second: list(b.subtracting(a))))
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Unternehmen vergleichen").font(.title2.weight(.semibold))
            HStack(spacing: 18) {
                picker("Analyse A", selection: $left, excluding: right)
                picker("Analyse B", selection: $right, excluding: left)
            }
            if let error {
                ContentUnavailableView("Profil nicht lesbar", systemImage: "exclamationmark.circle",
                                       description: Text(error))
            } else {
                VStack(spacing: 0) {
                    comparisonRow("Befund", first?.host ?? L10n.text("Analyse A"), second?.host ?? L10n.text("Analyse B"), heading: true)
                    Divider()
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                comparisonRow(row.id, row.first, row.second)
                                if row.id != rows.last?.id { Divider().padding(.leading, 14) }
                            }
                        }
                    }
                }
                .scopeCard()

            }
            HStack {
                Button { compareWithAI = true } label: { Label("KI-Vergleich", systemImage: "sparkles") }
                    .buttonStyle(ScopeControlStyle(height: 34)).disabled(first == nil || second == nil)
                Spacer()
                Button("Schließen") { dismiss() }.buttonStyle(ScopeControlStyle(height: 34)).keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 800, height: 565).background(ScopeTheme.canvas)
        .sheet(isPresented: $compareWithAI) {
            if let first, let second { AIView(report: first, area: .company, comparison: second) }
        }
        .task(id: [left, right]) {
            do {
                first = try records.first { $0.id == left }?.report()
                second = try records.first { $0.id == right }?.report()
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    private func picker(_ title: String, selection: Binding<UUID?>, excluding: UUID?) -> some View {
        ScopeSelect(label: title, options: records.filter { $0.id != excluding }.map {
            ScopeOption<UUID?>(id: $0.id, title: $0.host,
                               detail: $0.date.formatted(date: .abbreviated, time: .shortened))
        }, selection: selection)
    }

    private func comparisonRow(_ field: String, _ left: String, _ right: String, heading: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Text(L10n.finding(field)).font(.system(size: 12, weight: .semibold)).frame(width: 161, alignment: .leading)
            Text(left).font(.system(size: 12, weight: heading ? .semibold : .regular))
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Text(right).font(.system(size: 12, weight: heading ? .semibold : .regular))
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(heading ? ScopeTheme.rail : ScopeTheme.surface)
    }

    private func value(_ report: Report, _ area: Area, _ title: String) -> String {
        let rows = report.findings(area).filter { $0.title == title && $0.confidence != .unavailable }
        if rows.isEmpty { return L10n.text("Nicht verfügbar") }
        return rows.prefix(3).map {
            let suffix = $0.confidence == .confirmed ? "" : " (\(L10n.text($0.confidence.rawValue).localizedLowercase))"
            return $0.displayValue + suffix
        }.joined(separator: " / ")
    }

    private func count(_ report: Report, _ area: Area, _ title: String? = nil, group: String? = nil) -> String {
        report.findings(area).filter {
            (title == nil || $0.title == title) && (group == nil || $0.group == group)
                && $0.confidence != .unavailable && (area != .footprint || $0.link != nil)
        }.count.formatted()
    }

    private func list(_ values: Set<String>) -> String {
        values.isEmpty ? L10n.text("Keine in der Stichprobe") : values.sorted().joined(separator: ", ")
    }
}
