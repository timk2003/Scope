import AppKit
import SwiftData
import SwiftUI

struct WorkspaceView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedAnalysis.date, order: .reverse) private var records: [SavedAnalysis]
    @State private var state = WorkspaceState()
    @State private var finding: Finding?
    @State private var comparison = false
    @State private var deletion: SavedAnalysis?
    @State private var searchResults = ""
    @State private var exportMenu = false
    @State private var historyMenuKey: String?
    @FocusState private var urlFocused: Bool

    private var current: SavedAnalysis? { records.first { $0.id == state.report?.id } }

    var body: some View {
        WorkspaceChrome {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                topBar
                if state.busy || state.report != nil {
                    urlBar.padding(.horizontal, 27).padding(.vertical, 11)
                    rule
                }
                if let error = state.error {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        Text(error).font(.callout).textSelection(.enabled)
                        Spacer()
                        ScopeToolButton(title: "Meldung schließen", icon: "xmark") { state.error = nil }
                    }
                    .padding(.horizontal, 25).padding(.vertical, 5)
                    .background(ScopeTheme.rail)
                    rule
                }
                if state.busy {
                    AnalysisProgress(stages: state.stages, input: state.input)
                } else if let report = state.report {
                    reportView(report)
                } else {
                    startView
                }
            }
        }
        .padding(.top, 28)
        .background(alignment: .top) {
            HStack(spacing: 0) {
                ScopeTheme.rail.frame(width: 223)
                ScopeTheme.stroke.frame(width: 1)
                ScopeTheme.canvas
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .sheet(item: $finding) { finding in FindingDetail(finding: finding) }
        .sheet(isPresented: $comparison) { ComparisonView(records: records, first: current?.id) }
        .confirmationDialog("Analyse löschen?", isPresented: Binding(get: { deletion != nil }, set: {
            if !$0 { deletion = nil }
        })) {
            Button("Analyse löschen", role: .destructive) {
                if let record = deletion {
                    if state.report?.id == record.id { newAnalysis() }
                    context.delete(record)
                    save()
                    deletion = nil
                }
            }
            Button("Abbrechen", role: .cancel) { deletion = nil }
        } message: { Text("Das Profil wird aus dem lokalen Verlauf gelöscht.") }
        .task { if state.report == nil { urlFocused = true } }
    }

    private var rule: some View { Rectangle().fill(ScopeTheme.stroke).frame(height: 1) }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                ScopeMark(size: 27)
                Text("Scope").font(.system(size: 17, weight: .semibold)).tracking(-0.45)
                Spacer()
            }
            .padding(.horizontal, 15).frame(height: 53)

            Button(action: newAnalysis) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .medium))
                    Text("Neue Analyse")
                    Spacer()
                    Text("⌘ N").font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(ScopeControlStyle(height: 34))
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 15)
            .keyboardShortcut("n", modifiers: .command)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 17) {
                    if state.report != nil || state.busy {
                        VStack(alignment: .leading, spacing: 3) {
                            WorkspaceGroupLabel(title: "Analyse").padding(.leading, 7).padding(.bottom, 4)
                            ForEach(Area.allCases) { area in
                                Button { changeArea(area) } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: area.icon).font(.system(size: 12, weight: .medium)).frame(width: 17)
                                        Text(L10n.text(area.rawValue)).font(.system(size: 12, weight: state.area == area ? .semibold : .medium))
                                        Spacer()
                                        if state.area == area {
                                            Circle().fill(ScopeTheme.accent).frame(width: 5, height: 5)
                                        }
                                    }
                                    .foregroundStyle(state.area == area ? ScopeTheme.ink : .secondary)
                                    .frame(height: 31)
                                }
                                .buttonStyle(WorkspaceNavigationStyle(selected: state.area == area))
                                .accessibilityAddTraits(state.area == area ? .isSelected : [])
                                .disabled(state.busy)
                            }
                        }
                    }
                    let favorites = records.filter(\.isFavorite)
                    let saved = records.filter { $0.isSaved && !$0.isFavorite }
                    if !favorites.isEmpty { historyGroup("Favoriten", records: favorites) }
                    if !saved.isEmpty { historyGroup("Gespeicherte Profile", records: saved) }
                    if !records.isEmpty { historyGroup("Verlauf", records: records) }
                }
                .padding(.horizontal, 11).padding(.top, 4).padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            rule
            SettingsLink {
                Label("Einstellungen", systemImage: "gearshape")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 35)
            }
            .buttonStyle(WorkspaceNavigationStyle())
            .padding(.horizontal, 11).padding(.vertical, 7)
        }
    }

    private func historyGroup(_ title: String, records: [SavedAnalysis]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WorkspaceGroupLabel(title: title).padding(.leading, 7).padding(.bottom, 2)
            ForEach(records) { record in historyRow(record, group: title) }
        }
    }

    private func historyRow(_ record: SavedAnalysis, group: String) -> some View {
        let active = state.report?.id == record.id && !state.busy
        let key = group + record.id.uuidString
        return HStack(spacing: 0) {
            Button { open(record) } label: {
                HStack(spacing: 8) {
                    Image(systemName: record.isFavorite ? "star" : "clock")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(width: 15)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.host).font(.system(size: 12, weight: active ? .semibold : .medium)).lineLimit(1)
                        Text(record.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 35)
            }
            .buttonStyle(WorkspaceNavigationStyle(selected: active))
            .disabled(state.busy)
            .accessibilityAddTraits(active ? .isSelected : [])
            ScopeToolButton(title: L10n.format("Aktionen für %@", record.host), icon: "ellipsis") { historyMenuKey = key }
                .popover(isPresented: Binding(get: { historyMenuKey == key }, set: {
                    if !$0 && historyMenuKey == key { historyMenuKey = nil }
                }), arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 3) {
                        menuRow(record.isSaved ? "Profil entfernen" : "Profil speichern",
                                icon: record.isSaved ? "bookmark.slash" : "bookmark") {
                            record.isSaved.toggle()
                            save()
                            historyMenuKey = nil
                        }
                        menuRow(record.isFavorite ? "Favorit entfernen" : "Als Favorit markieren",
                                icon: record.isFavorite ? "star.slash" : "star") {
                            record.isFavorite.toggle()
                            save()
                            historyMenuKey = nil
                        }
                        menuRow("Erneut analysieren", icon: "arrow.clockwise") {
                            historyMenuKey = nil
                            do { start(try record.report().input.absoluteString) }
                            catch { state.error = error.localizedDescription }
                        }
                        .disabled(state.busy)
                        rule.padding(.vertical, 4)
                        menuRow("Aus Verlauf löschen", icon: "trash", primaryColor: .red) {
                            historyMenuKey = nil
                            deletion = record
                        }
                    }
                    .padding(7).frame(width: 205)
                }
        }
    }

    private var topBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let report = state.report, !state.busy {
                    Button { changeArea(.overview) } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "globe").foregroundStyle(.secondary)
                            Text(report.host).fontWeight(.semibold).lineLimit(1)
                        }
                        .frame(height: 32)
                    }
                    .buttonStyle(WorkspaceNavigationStyle())
                    Text("/").foregroundStyle(.tertiary).accessibilityHidden(true)
                    Text(L10n.text(state.area.rawValue)).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(L10n.text(state.busy ? "Analyse läuft" : "Arbeitsbereich"))
                        .foregroundStyle(.secondary).fontWeight(.medium)
                }
                Spacer(minLength: 10)
                HStack(spacing: 4) {
                    if let report = state.report, !state.busy {
                        ScopeToolButton(title: current?.isSaved == true ? "Profil entfernen" : "Profil speichern",
                                        icon: current?.isSaved == true ? "bookmark.fill" : "bookmark",
                                        emphasized: current?.isSaved == true) {
                            if let current { current.isSaved.toggle(); save() }
                        }
                        .disabled(current == nil)
                        ScopeToolButton(title: current?.isFavorite == true ? "Favorit entfernen" : "Als Favorit markieren",
                                        icon: current?.isFavorite == true ? "star.fill" : "star",
                                        emphasized: current?.isFavorite == true) {
                            if let current { current.isFavorite.toggle(); save() }
                        }
                        .disabled(current == nil)
                        ScopeToolButton(title: "Erneut analysieren", icon: "arrow.clockwise") { start(report.input.absoluteString) }
                        ScopeToolButton(title: "Exportieren", icon: "square.and.arrow.up", emphasized: exportMenu) { exportMenu.toggle() }
                            .popover(isPresented: $exportMenu, arrowEdge: .bottom) {
                                VStack(spacing: 3) {
                                    menuRow("PDF exportieren", icon: "doc.richtext") {
                                        exportMenu = false
                                        export(report, format: .pdf)
                                    }
                                    menuRow("JSON exportieren", icon: "curlybraces") {
                                        exportMenu = false
                                        export(report, format: .json)
                                    }
                                }
                                .padding(7).frame(width: 162)
                            }
                        Rectangle().fill(ScopeTheme.stroke).frame(width: 1, height: 18).padding(.horizontal, 3)
                    }
                    ScopeToolButton(title: "Profile vergleichen", icon: "rectangle.split.2x1") { comparison = true }
                        .disabled(records.count < 2 || state.busy)
                }
            }
            .font(.system(size: 12)).frame(height: 53).padding(.horizontal, 19)
            rule
        }
    }

    private func menuRow(_ title: String, icon: String, primaryColor: Color = ScopeTheme.ink,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(L10n.text(title), systemImage: icon)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(primaryColor)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 31)
        }
        .buttonStyle(WorkspaceNavigationStyle())
    }

    private var urlBar: some View {
        @Bindable var state = state
        return HStack(spacing: 8) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                TextField("Website-Adresse eingeben", text: $state.input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .accessibilityLabel("Website-Adresse")
                    .focused($urlFocused)
                    .onSubmit { start(state.input) }
                if !state.input.isEmpty && !state.busy {
                    Button { state.input = ""; urlFocused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Adresse leeren")
                }
                if !urlFocused {
                    Text("⌘ L").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(ScopeTheme.muted, in: RoundedRectangle(cornerRadius: 4)).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12).scopeField(focused: urlFocused)
            if state.busy {
                Button("Abbrechen") { state.cancel() }
                    .buttonStyle(ScopeControlStyle()).keyboardShortcut(.cancelAction)
            } else {
                WorkspaceAnalyzeButton { start(state.input) }
                    .disabled(state.input.cleaned.isEmpty)
            }
        }
        .background {
            Button("Adresse fokussieren") { urlFocused = true }
                .keyboardShortcut("l", modifiers: .command)
                .opacity(0).accessibilityHidden(true)
        }
    }

    private var startView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 13) {
                    ScopeMark(size: 40).padding(.bottom, 5)
                    Text("Website analysieren")
                        .font(.system(size: 43, weight: .semibold)).tracking(-1.9)
                        .accessibilityAddTraits(.isHeader)
                    Text("Technologien, Infrastruktur und Unternehmensdaten einer Website in einer Analyse.")
                        .font(.system(size: 14)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    urlBar.padding(.top, 7).frame(maxWidth: 650)
                }
                if !records.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Letzte Analysen").font(.system(size: 14, weight: .semibold))
                        VStack(spacing: 0) {
                            ForEach(records.prefix(5)) { record in
                                Button { open(record) } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "globe").font(.subheadline)
                                            .foregroundStyle(.secondary).frame(width: 20)
                                        Text(record.host).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                        Spacer()
                                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .frame(height: 40).contentShape(Rectangle())
                                }
                                .buttonStyle(WorkspaceNavigationStyle())
                                if record.id != records.prefix(5).last?.id { Divider().padding(.leading, 13) }
                            }
                        }
                        .scopeCard()
                    }
                    .frame(maxWidth: 650)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 37).padding(.top, 55).padding(.bottom, 36)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func reportView(_ report: Report) -> some View {
        if state.area == .overview {
            ScrollView {
                ReportOverview(report: report, open: changeArea)
                    .padding(.horizontal, 31).padding(.vertical, 27)
                    .frame(maxWidth: 1110).frame(maxWidth: .infinity)
            }
        } else {
            SectionResults(report: report, area: state.area, filter: $searchResults, select: { finding = $0 })
                .id(state.area)
        }
    }

    private func changeArea(_ area: Area) {
        state.area = area
        searchResults = ""
    }

    private func newAnalysis() {
        state.cancel()
        state.report = nil
        changeArea(.overview)
        state.input = ""
        state.error = nil
        Task { @MainActor in
            await Task.yield()
            urlFocused = true
        }
    }

    private func start(_ address: String) {
        urlFocused = false
        searchResults = ""
        state.launch(address) { report in
            context.insert(try SavedAnalysis(report: report))
            try context.save()
        }
    }

    private func open(_ record: SavedAnalysis) {
        do {
            let report = try record.report()
            state.input = report.input.absoluteString
            changeArea(.overview)
            state.error = nil
            state.report = report
            urlFocused = false
        } catch { state.error = error.localizedDescription }
    }

    private func save() {
        do { try context.save() }
        catch { state.error = error.localizedDescription }
    }

    private func export(_ report: Report, format: ReportExport.Format) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Scope-\(report.host).\(format.rawValue)"
        panel.allowedContentTypes = [format.contentType]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) { try ReportExport.write(report, format: format, to: url) }.value
                } catch { state.error = error.localizedDescription }
            }
        }
    }
}

struct AnalysisProgress: View {
    let stages: [Area: Stage]
    let input: String
    private var done: Int { Area.modules.filter { stages[$0] == .complete || stages[$0] == .limited }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Analyse läuft").font(.system(size: 37, weight: .semibold)).tracking(-1.2)
                    Text(input).font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("Fortschritt").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(L10n.format("%@ / %@ Module", done.formatted(), Area.modules.count.formatted())).font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    ScopeProgressTrack(completed: done, total: Area.modules.count, isRunning: true)
                }
                VStack(spacing: 0) {
                    ForEach(Area.allCases) { area in
                        let stage = stages[area] ?? .waiting
                        HStack(spacing: 10) {
                            Image(systemName: area.icon).foregroundStyle(.secondary).frame(width: 22)
                            Text(L10n.text(area.rawValue)).font(.system(size: 13, weight: .medium))
                            Spacer()
                            status(stage)
                            Text(L10n.text(stage.rawValue)).font(.system(size: 12))
                                .foregroundStyle(stage == .running ? ScopeTheme.accent : .secondary)
                                .frame(width: 136, alignment: .leading)
                        }
                        .padding(.horizontal, 13).frame(height: 40)
                        .background(stage == .running ? ScopeTheme.rail : .clear)
                        if area != .research { Divider().padding(.leading, 13) }
                    }
                }
                .scopeCard()
            }
            .padding(.horizontal, 30).padding(.vertical, 34)
            .frame(maxWidth: 760).frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder private func status(_ stage: Stage) -> some View {
        switch stage {
        case .running: ProgressView().controlSize(.mini).tint(ScopeTheme.accent).frame(width: 15)
        case .complete: Image(systemName: "checkmark.circle").foregroundStyle(.green).frame(width: 15)
        case .limited: Image(systemName: "circle.lefthalf.filled").foregroundStyle(.orange).frame(width: 15)
        case .waiting: Image(systemName: "circle").foregroundStyle(.tertiary).frame(width: 15)
        }
    }
}
