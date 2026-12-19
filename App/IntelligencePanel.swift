import AppKit
import SwiftUI

enum IntelligenceTab: String, CaseIterable {
    case standard = "Übersicht"
    case people = "Personen"
    case contacts = "Kontakte"
    case business = "Geschäft & Preise"
    case finance = "Finanzen"
    case relations = "Beziehungen"
    case platforms = "Plattformdetails"
    case marketing = "Marketing"
    case competitors = "Wettbewerbsumfeld"

    static func tabs(for area: Area) -> [Self] {
        switch area {
        case .company: [.standard, .people, .contacts, .business, .finance, .relations]
        case .technology: [.standard, .platforms]
        case .footprint: [.standard, .marketing]
        case .research: [.standard, .competitors]
        default: []
        }
    }

    var icon: String {
        switch self {
        case .standard: "square.grid.2x2"
        case .people: "person.2"
        case .contacts: "person.crop.rectangle"
        case .business: "tag"
        case .finance: "chart.bar"
        case .relations: "point.3.connected.trianglepath.dotted"
        case .platforms: "shippingbox"
        case .marketing: "megaphone"
        case .competitors: "arrow.left.arrow.right"
        }
    }
}

struct IntelligencePanel: View {
    let report: Report
    let tab: IntelligenceTab
    let filter: String
    let select: (Finding) -> Void
    @State private var aiPerson: ProfessionalProfile?
    @State private var contactPerson: ProfessionalProfile?

    private var data: Intelligence { report.intelligence ?? Intelligence() }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 15) {
                switch tab {
                case .people: people
                case .contacts: contacts
                case .business:
                    priceTable
                    findings(data.business)
                case .finance: findings(data.finances)
                case .relations: findings(data.relations)
                case .platforms: findings(data.platforms)
                case .marketing:
                    Text("Öffentliche Kanäle und beobachtete Integrationen sind getrennt aufgeführt. Tracking-Signale belegen keine laufenden Kampagnen.")
                        .font(.caption).foregroundStyle(ScopeTheme.subdued)
                    findings(data.marketing)
                case .competitors: findings(data.competitors)
                case .standard: EmptyView()
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: 1110)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .sheet(item: $aiPerson) { person in AIView(report: report, area: .company, person: person) }
        .sheet(item: $contactPerson) { person in contactProfile(person) }
    }

    private func matches(_ values: String...) -> Bool {
        let term = filter.cleaned
        return term.isEmpty || values.contains { $0.localizedCaseInsensitiveContains(term) }
    }

    private func empty() -> some View {
        ContentUnavailableView("Keine belegten Angaben", systemImage: tab.icon,
                               description: Text(report.intelligence == nil
                                   ? L10n.text("Führe eine neue Analyse aus, um diese Angaben zu erfassen.")
                                   : L10n.text("Die ausgewertete Stichprobe enthält keine passenden Belege.")))
            .frame(maxWidth: .infinity, minHeight: 230)
    }

    @ViewBuilder
    private var people: some View {
        let items = data.people.filter {
            matches($0.name) || $0.evidence.contains { matches($0.displayTitle, $0.displayValue) }
        }
        if items.isEmpty { empty() }
        ForEach(items) { person in
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(person.evidence) { item in
                        Button { select(item) } label: { FindingRow(finding: item) }.buttonStyle(ScopeHoverStyle())
                    }
                    if let imageSource = person.photoSource, let photoURL = person.photoURL {
                        Link(destination: photoURL) { Label("Bildquelle", systemImage: "photo") }
                            .help(imageSource.url.absoluteString)
                    }
                    Button { aiPerson = person } label: { Label("KI-Porträt", systemImage: "sparkles") }
                        .buttonStyle(ScopeControlStyle(height: 30))
                }
                .padding(.top, 9)
            } label: {
                HStack(spacing: 10) {
                    if let data = person.photo, let avatar = NSImage(data: data) {
                        Image(nsImage: avatar).resizable().scaledToFill().frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    } else {
                        Image(systemName: "person.crop.square").foregroundStyle(ScopeTheme.subdued)
                            .frame(width: 40, height: 40).background(ScopeTheme.muted, in: RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(person.name).font(.headline)
                        Text(Array(Set(person.roles.map(\.displayValue))).sorted().prefix(4).joined(separator: " · "))
                            .font(.caption).foregroundStyle(ScopeTheme.subdued).lineLimit(2)
                    }
                    Spacer()
                    if let link = person.linkedIn {
                        Link(destination: link) { Label("LinkedIn", systemImage: "arrow.up.right") }
                            .buttonStyle(ScopeControlStyle(height: 28))
                    }
                }
            }
            .padding(12)
            .scopeCard()
        }
    }

    @ViewBuilder
    private var contacts: some View {
        let items = data.contacts.filter { item in matches(item.value, L10n.text(item.function), L10n.text(item.kind.rawValue)) }
        if items.isEmpty { empty() }
        ForEach(Array(Set(items.map(\.function))).sorted(), id: \.self) { function in
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.text(function)).font(.headline)
                VStack(spacing: 0) {
                    ForEach(items.filter { $0.function == function }) { item in
                        contactRow(item)
                        if item.id != items.last(where: { $0.function == function })?.id { Divider() }
                    }
                }
                .scopeCard()
            }
        }
    }

    private func contactRow(_ item: BusinessContact) -> some View {
        let person = data.people.first { $0.id == item.personID }
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 5) {
                ForEach([item.source] + item.alternateSources, id: \.url) { source in
                    Link(destination: source.url) {
                        Text(source.url.absoluteString + " · " + source.retrievedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).lineLimit(1)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        } label: {
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.kind == .form ? L10n.text("Kontaktformular") : item.value)
                        .font(.callout.weight(.medium)).lineLimit(1)
                    Text(person?.name ?? L10n.text(item.kind.rawValue)).font(.caption).foregroundStyle(ScopeTheme.subdued)
                }
                Spacer()
                ScopeToolButton(title: "Wert kopieren", icon: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.value, forType: .string)
                }
                if let link = item.link {
                    Link(destination: link) {
                        Image(systemName: item.kind == .email ? "envelope" : (item.kind == .phone ? "phone" : "arrow.up.right"))
                    }
                    .buttonStyle(ScopeControlStyle(height: 28))
                    .accessibilityLabel("Kontakt öffnen")
                }
                if let person {
                    ScopeToolButton(title: "Berufliches Profil öffnen", icon: "person.crop.circle") { contactPerson = person }
                    if let link = person.linkedIn {
                        Link("LinkedIn", destination: link).buttonStyle(ScopeControlStyle(height: 28))
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func contactProfile(_ person: ProfessionalProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(person.name).font(.title2.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(person.evidence) { finding in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(finding.displayTitle).font(.caption.weight(.medium)).foregroundStyle(ScopeTheme.subdued)
                            Text(finding.displayValue).font(.callout).textSelection(.enabled)
                            if let source = finding.source {
                                Link("Originalquelle öffnen", destination: source.url).font(.caption)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Schließen") { contactPerson = nil }
                .buttonStyle(ScopeControlStyle(height: 30)).keyboardShortcut(.cancelAction)
        }
        .padding(22).frame(width: 455, height: 395)
        .background(ScopeTheme.canvas)
    }

    @ViewBuilder
    private var priceTable: some View {
        let offers = data.offers.filter { matches($0.name, $0.displayPrice) }
        if !offers.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("Öffentliche Preise").font(.headline)
                VStack(spacing: 0) {
                    ForEach(offers) { offer in
                        HStack(spacing: 10) {
                            Text(offer.name).font(.callout.weight(.medium))
                            Spacer()
                            Text(offer.displayPrice).monospacedDigit().foregroundStyle(ScopeTheme.subdued)
                            ScopeToolButton(title: "Belege anzeigen", icon: "doc.text.magnifyingglass") { select(offer.finding) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        if offer.id != offers.last?.id { Divider() }
                    }
                }.scopeCard()
            }
        }
    }

    @ViewBuilder
    private func findings(_ source: [Finding]) -> some View {
        let rows = source.filter { matches($0.displayTitle, $0.displayValue, $0.displayGroup, $0.displayDetail ?? "") }
        if rows.isEmpty && (tab != .business || data.offers.isEmpty) { empty() }
        let groups = Dictionary(grouping: rows, by: \.group)
        ForEach(groups.keys.sorted(), id: \.self) { group in
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.finding(group)).font(.headline)
                VStack(spacing: 0) {
                    let items = groups[group, default: []]
                    ForEach(items) { item in
                        Button { select(item) } label: { FindingRow(finding: item) }
                            .buttonStyle(ScopeHoverStyle())
                            .contextMenu { FindingActions(finding: item) }
                        if item.id != items.last?.id { Divider() }
                    }
                }.scopeCard()
            }
        }
    }
}
