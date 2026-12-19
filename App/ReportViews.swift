import AppKit
import SwiftUI

struct ReportOverview: View {
    let report: Report
    let open: (Area) -> Void

    private var stack: [Finding] {
        report.findings(.technology).filter { $0.confidence != .unavailable }.sorted {
            let first = $0.technology?.score ?? 0
            let second = $1.technology?.score ?? 0
            return first == second ? $0.title < $1.title : first > second
        }
    }

    private var pageCount: Int { report.findings(.seo).filter { $0.title == "Status" }.count }
    private var profileCount: Int {
        report.findings(.footprint).filter { ["Website-Verweise", "Externe Profile"].contains($0.group) && $0.link != nil }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 13) {
                favicon
                VStack(alignment: .leading, spacing: 4) {
                    Text(report.host)
                        .font(.system(size: 37, weight: .semibold)).tracking(-1.45)
                        .lineLimit(1).minimumScaleFactor(0.7).textSelection(.enabled)
                        .accessibilityAddTraits(.isHeader)
                    if report.name != report.host || !report.title.isEmpty {
                        Text(report.name != report.host ? report.name : report.title)
                            .font(.system(size: 13)).foregroundStyle(.secondary)
                            .lineLimit(1).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 10)
                Link(destination: report.finalURL) {
                    Label("Website", systemImage: "arrow.up.right")
                        .font(.system(size: 12, weight: .medium))
                        .frame(height: 32)
                }
                .buttonStyle(ScopeControlStyle(height: 34))
                .accessibilityLabel("Originalwebsite öffnen")
            }

            HStack(spacing: 0) {
                metric("HTML-Seiten", count: pageCount, area: .seo)
                verticalRule
                metric("Technologien", count: stack.count, area: .technology)
                verticalRule
                metric("Profilverweise", count: profileCount, area: .footprint)
            }
            .scopeCard()

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 15) {
                    areas.frame(minWidth: 350)
                    summary.frame(width: 247)
                }
                VStack(alignment: .leading, spacing: 15) {
                    areas
                    summary
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var favicon: some View {
        Group {
            if let data = report.siteIcon, let icon = NSImage(data: data) {
                Image(nsImage: icon).renderingMode(.original).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 38, height: 38)
            } else {
                Text(report.host.replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression).prefix(1).uppercased())
                    .font(.system(size: 25, weight: .semibold))
            }
        }
        .frame(width: 55, height: 55)
        .background(ScopeTheme.rail, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(ScopeTheme.stroke).allowsHitTesting(false) }
        .accessibilityHidden(true)
    }

    private var areas: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Analysebereiche").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("Befunde").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13).frame(height: 43)
            separator
            ForEach(Area.modules) { area in
                let rows = report.findings(area)
                let count = rows.filter { $0.confidence != .unavailable }.count
                let partial = rows.contains { $0.confidence == .unavailable }
                Button { open(area) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: area.icon).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary).frame(width: 20)
                        Text(L10n.text(area.rawValue)).font(.system(size: 13, weight: .medium))
                        Spacer()
                        if partial {
                            Circle().fill(.orange.opacity(0.78)).frame(width: 5, height: 5)
                                .accessibilityLabel("Teilweise verfügbar")
                        }
                        Text(count.formatted())
                            .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary).padding(.leading, 3)
                    }
                    .padding(.horizontal, 4).frame(height: 41)
                }
                .buttonStyle(WorkspaceNavigationStyle())
                if area != .research { separator.padding(.leading, 13) }
            }
        }
        .scopeCard()
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Tech-Stack").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { open(.technology) } label: {
                    Image(systemName: "arrow.up.right").font(.caption).frame(width: 27, height: 27)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("Technologien öffnen")
            }
            .padding(.horizontal, 13).frame(height: 43)
            separator
            if stack.isEmpty {
                Text("Keine Technologien belegt").font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 13).frame(height: 43)
            } else {
                ForEach(stack.prefix(5)) { finding in
                    HStack(spacing: 8) {
                        Text(finding.displayTitle).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 3)
                        if let version = finding.technology?.versions.first {
                            Text(version).font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 111, alignment: .trailing)
                                .help(version)
                        }
                    }
                    .padding(.horizontal, 13).frame(height: 36)
                    if finding.id != stack.prefix(5).last?.id { separator.padding(.leading, 13) }
                }
            }
            separator
            Label(report.createdAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 13).frame(height: 37)
        }
        .scopeCard()
    }

    private var separator: some View { Rectangle().fill(ScopeTheme.stroke).frame(height: 1) }
    private var verticalRule: some View { Rectangle().fill(ScopeTheme.stroke).frame(width: 1, height: 35) }

    private func metric(_ title: String, count: Int, area: Area) -> some View {
        Button { open(area) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text(title)).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.caption2.weight(.medium)).foregroundStyle(.tertiary)
                }
                Text(count.formatted()).font(.system(size: 25, weight: .semibold).monospacedDigit())
                    .tracking(-0.65)
            }
            .padding(.vertical, 12).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(WorkspaceNavigationStyle())
    }
}

struct SectionResults: View {
    let report: Report
    let area: Area
    @Binding var filter: String
    let select: (Finding) -> Void
    @State private var showAI = false
    @State private var tab = IntelligenceTab.standard

    private var rows: [Finding] {
        let terms = filter.cleaned
        let rows = report.findings(area)
        if terms.isEmpty { return rows }
        return rows.filter { row in
            let groups = row.technology?.categories.map(\.rawValue) ?? []
            let fields: [String?] = [row.displayGroup, row.displayTitle, row.displayValue, row.source?.url.absoluteString, row.displayDetail]
            return (fields.compactMap { $0 } + groups.map { L10n.text($0) })
                .contains { $0.localizedCaseInsensitiveContains(terms) }
        }
    }

    private var groups: [String] {
        var seen: Set<String> = []
        return rows.map(\.group).filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: area.icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(ScopeTheme.ink)
                    .frame(width: 41, height: 41)
                    .background(ScopeTheme.muted, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.text(area.rawValue)).font(.system(size: 26, weight: .semibold)).tracking(-0.55)
                    Text(report.host).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if area == .research || area == .company || area == .seo {
                    Button { showAI = true } label: { Label("KI-Auswertung", systemImage: "sparkles") }
                        .buttonStyle(ScopeControlStyle(height: 34))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 21)
            .padding(.bottom, 14)
            let tabs = IntelligenceTab.tabs(for: area)
            if !tabs.isEmpty {
                HStack(spacing: 4) {
                    ForEach(tabs, id: \.self) { item in
                        Button { tab = item; filter = "" } label: {
                            Text(L10n.text(item.rawValue)).font(.caption.weight(.medium))
                                .fixedSize().padding(.horizontal, 4)
                        }
                        .buttonStyle(WorkspaceNavigationStyle(selected: tab == item))
                        .accessibilityAddTraits(tab == item ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 11)
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Befunde filtern", text: $filter).textFieldStyle(.plain)
                    .accessibilityLabel("Befunde filtern")
                if !filter.isEmpty {
                    Button { filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Filter leeren")
                }
                let count = area == .technology ? Set(rows.filter { $0.confidence != .unavailable }.map(\.title)).count : rows.count
                let label = area == .technology ? (count == 1 ? "Technologie" : "Technologien (Anzahl)")
                    : (count == 1 ? "Eintrag" : "Einträge")
                if tab == .standard {
                    Text(count.formatted() + " " + L10n.text(label))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 10)
            .scopeField()
            .padding(.horizontal, 24)
            if area == .seo {
                Text("Keywords und Themen stammen aus redaktionellen Inhalten und sind nach Sprache getrennt.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 25).padding(.top, 9)
            }
            if tab != .standard {
                IntelligencePanel(report: report, tab: tab, filter: filter, select: select)
                    .id(tab)
            } else if groups.isEmpty {
                ContentUnavailableView("Keine passenden Befunde", systemImage: "line.3.horizontal.decrease.circle")
                    .frame(maxHeight: .infinity)
            } else if area == .technology && report.findings(.technology).contains(where: { $0.technology != nil }) {
                ScrollView {
                    TechnologyResultGroups(findings: rows, select: select)
                        .padding(.horizontal, 24).padding(.vertical, 16)
                }
                .defaultScrollAnchor(.top)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 17) {
                        ForEach(groups, id: \.self) { group in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(L10n.finding(group)).font(.headline).padding(.leading, 2)
                                VStack(spacing: 0) {
                                    let items = rows.filter { $0.group == group }
                                    ForEach(items) { row in
                                        Button { select(row) } label: {
                                            FindingRow(finding: row)
                                        }
                                        .buttonStyle(ScopeHoverStyle())
                                        .contextMenu { FindingActions(finding: row) }
                                        if row.id != items.last?.id { Divider().padding(.leading, 13) }
                                    }
                                }
                                .scopeCard()
                            }
                        }
                    }
                    .padding(.horizontal, 24).padding(.vertical, 16)
                }
                .defaultScrollAnchor(.top)
            }
        }
        .sheet(isPresented: $showAI) { AIView(report: report, area: area) }
    }
}

struct FindingRow: View {
    let finding: Finding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: finding.confidence.symbol)
                .font(.caption).foregroundStyle(finding.confidence.color)
                .frame(width: 15).accessibilityLabel(L10n.text(finding.confidence.rawValue))
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.displayTitle).font(.callout.weight(.semibold)).lineLimit(2)
                if let source = finding.source {
                    Text(L10n.finding(source.name)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: 158, alignment: .leading)
            Text(finding.displayValue).font(.callout).foregroundStyle(.secondary)
                .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

extension Confidence {
    var symbol: String {
        switch self {
        case .confirmed: "checkmark.circle.fill"
        case .probable: "circle.lefthalf.filled"
        case .unavailable: "minus.circle"
        case .conflicting: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .confirmed: .green
        case .probable: .accentColor
        case .unavailable: .secondary
        case .conflicting: .orange
        }
    }
}

struct FindingActions: View {
    let finding: Finding

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(finding.displayValue, forType: .string)
        } label: { Label("Wert kopieren", systemImage: "doc.on.doc") }
        if let source = finding.source {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(source.url.absoluteString, forType: .string)
            } label: { Label("Quellen-URL kopieren", systemImage: "link") }
            Link(destination: source.url) { Label("Originalquelle öffnen", systemImage: "arrow.up.right") }
        }
        if let link = finding.link, link != finding.source?.url {
            Link(destination: link) { Label("Ziel öffnen", systemImage: "arrow.up.right.square") }
        }
    }
}

struct FindingDetail: View {
    let finding: Finding
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(finding.displayGroup).font(.subheadline).foregroundStyle(.secondary)
                    Text(finding.displayTitle).font(.title2.weight(.semibold))
                    Label([finding.confidence.rawValue, finding.origin?.rawValue].compactMap { $0 }.map { L10n.text($0) }.joined(separator: " · "),
                          systemImage: finding.confidence.symbol)
                        .font(.caption.weight(.medium)).foregroundStyle(finding.confidence.color)
                    Text(finding.displayValue).font(.body).textSelection(.enabled)
                    if let detail = finding.displayDetail, !detail.isEmpty {
                        Text(detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    if let source = finding.source {
                        Divider()
                        Text(L10n.finding(source.name) + " · " + source.retrievedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        Link(source.url.absoluteString, destination: source.url).font(.callout)
                    }
                    if let link = finding.link, link != finding.source?.url {
                        Link(link.absoluteString, destination: link).font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Divider()
            HStack {
                Menu("Aktionen") { FindingActions(finding: finding) }
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(15)
        }
        .frame(width: 590, height: 410)
    }
}

struct AIView: View {
    let report: Report
    let comparison: Report?
    let person: ProfessionalProfile?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("router.model") private var model = "openrouter/free"
    @AppStorage("router.paid") private var paid = false
    @State private var mode: RouterTask
    @State private var question = ""
    @State private var output: Router.Answer?
    @State private var error: String?
    @State private var work: Task<Void, Never>?

    init(report: Report, area: Area, comparison: Report? = nil, person: ProfessionalProfile? = nil) {
        self.report = report
        self.comparison = comparison
        self.person = person
        let initial: RouterTask = person != nil ? .person : (comparison != nil ? .competition : (area == .seo ? .seo : (area == .company ? .company : .research)))
        _mode = State(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("KI-Auswertung", systemImage: "sparkles").font(.title2.weight(.semibold))
            Text(L10n.format("Scope sendet ausgewählte öffentliche Befunde und deine Frage an %@ über OpenRouter.", model))
                .font(.callout).foregroundStyle(.secondary)
            if let person {
                Text(person.name).font(.headline)
            } else {
                ScopeSelect(label: "Aufgabe", options: RouterTask.allCases.filter { $0 != .person }.map {
                    ScopeOption(id: $0, title: L10n.text($0.rawValue))
                }, selection: $mode)
                .disabled(work != nil)
            }
            if mode == .question {
                TextField("Frage zum Unternehmen", text: $question, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(2...4).disabled(work != nil)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
            }
            if let output {
                VStack(alignment: .leading, spacing: 8) {
                    Label("KI-generierte Antwort", systemImage: "sparkles")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(output.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            if output.citations.isEmpty {
                                Text("Das Modell hat keine der übergebenen Quellen-IDs zitiert.")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Divider()
                                Text("Quellen zur Auswertung").font(.caption.weight(.semibold))
                                ForEach(output.citations) { source in
                                    Link("[\(source.id)] \(L10n.finding(source.title)) · \(source.url.host() ?? "")", destination: source.url)
                                        .font(.caption)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .scopeCard()
            } else {
                Spacer()
            }
            HStack {
                SettingsLink { Text("OpenRouter-Einstellungen") }
                Spacer()
                if work != nil {
                    ProgressView().controlSize(.small)
                    Button("Abbrechen") { work?.cancel() }
                } else {
                    Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Auswerten") { run() }
                        .buttonStyle(ScopeControlStyle(primary: true))
                        .disabled(mode == .question && question.cleaned.isEmpty)
                }
            }
        }
        .padding(23)
        .frame(width: 620, height: 460)
        .onDisappear { work?.cancel() }
    }

    private func run() {
        output = nil
        error = nil
        work = Task {
            defer { work = nil }
            do {
                let answer = try await Router.answer(report: report, comparison: comparison, task: mode,
                                                   question: mode == .question ? question : "", model: model, paid: paid, person: person)
                try Task.checkCancellation()
                output = answer
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
