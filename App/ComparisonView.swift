import SwiftUI

struct ComparisonView: View {
    private struct Row: Identifiable {
        let id: String
        let first: String
        let second: String
        var firstSources: [URL] = []
        var secondSources: [URL] = []
    }

    let records: [SavedAnalysis]
    @Environment(\.dismiss) private var dismiss
    @State private var left: UUID?
    @State private var right: UUID?
    @State private var first: Report?
    @State private var second: Report?
    @State private var error: String?
    @State private var compareWithAI = false
    @State private var snapshot = false
    @State private var evidence: Finding?

    init(records: [SavedAnalysis], first: UUID?) {
        self.records = records
        let initial = first ?? records.first?.id
        _left = State(initialValue: initial)
        let currentHost = records.first(where: { $0.id == initial })?.host
        let previous = records.first { $0.id != initial && $0.host == currentHost } ?? records.first { $0.id != initial }
        _right = State(initialValue: previous?.id)
        _snapshot = State(initialValue: previous != nil && previous?.host == currentHost)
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
        let fields: [(String, [Finding], [Finding])] = [
            ("Öffentliche Preise", first.intelligence?.offers.map(\.finding) ?? [], second.intelligence?.offers.map(\.finding) ?? []),
            ("Produkte & Dienstleistungen", compareBusiness(first, group: "Produkte & Dienstleistungen"), compareBusiness(second, group: "Produkte & Dienstleistungen")),
            ("Zielgruppen", compareBusiness(first, group: "Zielgruppen"), compareBusiness(second, group: "Zielgruppen")),
            ("Produktmerkmale", compareBusiness(first, group: "Produktmerkmale"), compareBusiness(second, group: "Produktmerkmale")),
            ("Öffentliche Kanäle", first.intelligence?.marketing.filter { $0.group == "Öffentliche Kanäle" } ?? [],
             second.intelligence?.marketing.filter { $0.group == "Öffentliche Kanäle" } ?? []),
            ("Unternehmenskennzahlen", first.intelligence?.finances.filter { $0.group == "Unternehmenskennzahlen" } ?? [],
             second.intelligence?.finances.filter { $0.group == "Unternehmenskennzahlen" } ?? []),
            ("Seitentitel", first.findings(.seo).filter { $0.title == "Seitentitel" }, second.findings(.seo).filter { $0.title == "Seitentitel" }),
            ("Überschriften", first.findings(.seo).filter { $0.title == "Überschriften" }, second.findings(.seo).filter { $0.title == "Überschriften" })
        ]
        for (title, firstRows, secondRows) in fields {
            result.append(Row(id: title, first: summary(firstRows, label: title), second: summary(secondRows, label: title),
                              firstSources: sources(firstRows), secondSources: sources(secondRows)))
        }
        let a = Set(first.findings(.technology).filter { $0.confidence != .unavailable }.map(\.title))
        let b = Set(second.findings(.technology).filter { $0.confidence != .unavailable }.map(\.title))
        let shared = list(a.intersection(b))
        result.append(Row(id: "Gemeinsame Technologien", first: shared, second: shared))
        result.append(Row(id: "Nur in dieser Analyse erkannt", first: list(a.subtracting(b)), second: list(b.subtracting(a))))
        return result
    }

    private var canShowSnapshot: Bool {
        guard let first, let second else { return false }
        return SnapshotDiff.sameSite(first, second)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(snapshot && canShowSnapshot ? L10n.text("Analysen im Zeitvergleich") : L10n.text("Unternehmen vergleichen"))
                    .font(.title2.weight(.semibold))
                Spacer()
                if canShowSnapshot {
                    Button(snapshot ? L10n.text("Profilvergleich") : L10n.text("Zeitvergleich")) { snapshot.toggle() }
                        .buttonStyle(ScopeControlStyle(height: 32))
                }
            }
            HStack(spacing: 18) {
                picker("Analyse A", selection: $left, excluding: right)
                picker("Analyse B", selection: $right, excluding: left)
            }
            if let error {
                ContentUnavailableView("Profil nicht lesbar", systemImage: "exclamationmark.circle",
                                       description: Text(error))
            } else if snapshot && canShowSnapshot, let first, let second {
                snapshotRows(first, second)
            } else {
                VStack(spacing: 0) {
                    comparisonRow("Befund", first?.host ?? L10n.text("Analyse A"), second?.host ?? L10n.text("Analyse B"), heading: true)
                    Divider()
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                comparisonRow(row.id, row.first, row.second, leftLinks: row.firstSources, rightLinks: row.secondSources)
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
        .sheet(item: $evidence) { FindingDetail(finding: $0) }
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

    private func comparisonRow(_ field: String, _ left: String, _ right: String, heading: Bool = false,
                               leftLinks: [URL] = [], rightLinks: [URL] = []) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Text(L10n.finding(field)).font(.system(size: 12, weight: .semibold)).frame(width: 161, alignment: .leading)
            comparisonCell(left, heading: heading, links: leftLinks)
            comparisonCell(right, heading: heading, links: rightLinks)
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(heading ? ScopeTheme.rail : ScopeTheme.surface)
    }

    private func comparisonCell(_ value: String, heading: Bool, links: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 12, weight: heading ? .semibold : .regular)).textSelection(.enabled)
            if !links.isEmpty {
                HStack(spacing: 7) {
                    ForEach(Array(links.enumerated()), id: \.element) { index, link in
                        Link(destination: link) {
                            Image(systemName: "arrow.up.right.square").font(.caption)
                        }
                        .help(link.absoluteString)
                        .accessibilityLabel(L10n.format("Quelle %@", String(index + 1)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func snapshotRows(_ a: Report, _ b: Report) -> some View {
        let (before, after) = a.createdAt < b.createdAt ? (a, b) : (b, a)
        let changes = SnapshotDiff.compare(before, after)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Der Vergleich zeigt Unterschiede zwischen zwei Stichproben. Ein fehlender Befund kann auch durch eine geänderte Abdeckung entstehen.")
                .font(.caption).foregroundStyle(.secondary)
            if before.intelligence == nil || after.intelligence == nil {
                Text("Für Personen, Preise und Beziehungen müssen beide Analysen mit dieser Version erstellt worden sein.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                comparisonRow("Befund", before.createdAt.formatted(), after.createdAt.formatted(), heading: true)
                Divider()
                if changes.isEmpty {
                    ContentUnavailableView("Keine belegten Änderungen", systemImage: "clock")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(changes) { change in
                                HStack(alignment: .top, spacing: 13) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(L10n.finding(change.title)).font(.callout.weight(.medium))
                                        Text(L10n.text(change.group) + " · " + L10n.text(change.kind))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }.frame(width: 161, alignment: .leading)
                                    snapshotCell(change.before)
                                    snapshotCell(change.after)
                                }.padding(12)
                                Divider()
                            }
                        }
                    }
                }
            }.scopeCard()
        }
    }

    private func snapshotCell(_ findings: [Finding]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if findings.isEmpty {
                Text("Nicht beobachtet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(findings.prefix(5)) { finding in
                Button { evidence = finding } label: {
                    Label(finding.displayValue, systemImage: "arrow.up.right")
                        .font(.caption).multilineTextAlignment(.leading)
                }.buttonStyle(.plain)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func compareBusiness(_ report: Report, group: String) -> [Finding] {
        report.intelligence?.business.filter { $0.group == group } ?? []
    }

    private func summary(_ rows: [Finding], label: String) -> String {
        if rows.isEmpty { return L10n.text("Nicht verfügbar") }
        var seen: Set<String> = []
        let lines = rows.compactMap { row -> String? in
            let value = row.displayValue
            let line = (label == "Öffentliche Preise" || label == "Unternehmenskennzahlen")
                ? row.displayTitle + " · " + value : value
            return seen.insert(line).inserted ? line : nil
        }
        return lines.prefix(8).joined(separator: "\n")
    }

    private func sources(_ rows: [Finding]) -> [URL] {
        var seen: Set<URL> = []
        return rows.prefix(8).compactMap { $0.source?.url }.filter { seen.insert($0).inserted }.prefix(5).map { $0 }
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
