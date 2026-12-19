import AppKit
import SwiftUI

struct TechnologySettings: View {
    @AppStorage("technology.browserEnabled") private var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            Text("Technologien").font(.system(size: 28, weight: .semibold)).tracking(-0.75)
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Website zusätzlich mit WebKit analysieren", isOn: $enabled)
                    .toggleStyle(.switch).font(.system(size: 13, weight: .medium))
                Text("Scope lädt die Startseite in einem temporären Browserkontext. Die Website kann dabei öffentliche Ressourcen nachladen.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).scopeCard()
            Spacer()
        }
        .padding(24)
    }
}

struct TechnologyResultGroups: View {
    let findings: [Finding]
    let select: (Finding) -> Void
    @State private var expanded: Set<UUID> = []

    private var technologies: [Finding] {
        findings.filter { $0.technology != nil }
    }

    var body: some View {
        let categories = TechCategory.allCases.compactMap { category -> (TechCategory, [Finding])? in
            let rows = technologies.filter { $0.technology?.categories.contains(category) == true }
            return rows.isEmpty ? nil : (category, rows)
        }
        VStack(alignment: .leading, spacing: 16) {
            ForEach(categories, id: \.0) { category, items in
                VStack(alignment: .leading, spacing: 7) {
                    Text(L10n.text(category.rawValue)).font(.headline).padding(.leading, 2)
                    VStack(spacing: 0) {
                        ForEach(items) { finding in
                            if let detection = finding.technology {
                                technologyRow(finding, details: detection)
                                if finding.id != items.last?.id { Divider().padding(.leading, 14) }
                            }
                        }
                    }
                    .scopeCard()
                }
            }
            ForEach(findings.filter { $0.technology == nil }) { finding in
                Button { select(finding) } label: {
                    HStack(alignment: .top) {
                        Image(systemName: finding.confidence.symbol).foregroundStyle(finding.confidence.color)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(finding.title).font(.callout.weight(.semibold))
                            Text(finding.displayValue).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScopeHoverStyle(card: true))
            }
        }
    }

    private func technologyRow(_ finding: Finding, details: TechnologyDetails) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded.contains(finding.id) { expanded.remove(finding.id) }
                else { expanded.insert(finding.id) }
            } label: {
                HStack(spacing: 10) {
                    glyph(details.icon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(finding.title).font(.callout.weight(.semibold))
                        if !details.versions.isEmpty {
                            Text(details.versions.joined(separator: " / "))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(details.versions.count > 1 ? .orange : .secondary)
                        } else if finding.title == "HTTP/3" {
                            Text(L10n.text(details.evidence.contains { $0.method == "Ausgehandeltes Protokoll" }
                                           ? "Ausgehandelt" : "Über Alt-Svc angekündigt"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else if details.inferred {
                            Text("Abgeleitet").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        ProgressView(value: Double(details.score), total: 100).frame(width: 42)
                        Text("\(details.score)/100").font(.system(.caption, design: .monospaced))
                    }
                    .accessibilityLabel(L10n.format("Signalstärke %@ von 100", details.score.formatted()))
                    .foregroundStyle(.secondary)
                    Image(systemName: expanded.contains(finding.id) ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).frame(width: 13)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle())
            }
            .buttonStyle(ScopeHoverStyle())
            .accessibilityHint(L10n.text(expanded.contains(finding.id) ? "Belege ausblenden" : "Belege anzeigen"))
            .contextMenu { FindingActions(finding: finding) }
            if expanded.contains(finding.id) {
                Divider().padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 9) {
                    if let url = details.officialURL {
                        Link(destination: url) { Label("Offizielle Website", systemImage: "arrow.up.right") }
                            .font(.caption.weight(.medium))
                    }
                    ForEach(details.evidence, id: \.self) { evidence in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.finding(evidence.method) + (evidence.version.map { " · Version " + $0 } ?? ""))
                                .font(.caption.weight(.semibold))
                            Text(evidence.displaySample).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            Link(evidence.source.url.absoluteString, destination: evidence.source.url)
                                .font(.caption2).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    if details.versions.count > 1 {
                        Label("Mehrere Versionen im Stichprobenumfang belegt", systemImage: "circle.lefthalf.filled")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func glyph(_ slug: String?) -> some View {
        Group {
            if let slug, let url = Bundle.main.url(forResource: "tech-" + slug, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().frame(width: 15, height: 15)
            } else {
                Image(systemName: "cpu").font(.system(size: 14))
            }
        }
        .foregroundStyle(ScopeTheme.ink)
        .frame(width: 27, height: 27)
        .background(ScopeTheme.muted, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}
