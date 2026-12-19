import SwiftUI

struct ScopeMark: View {
    var size: CGFloat = 29
    var body: some View {
        Image(.scopeBrand)
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct WorkspaceChrome<Navigation: View, Detail: View>: View {
    @ViewBuilder let navigation: Navigation
    @ViewBuilder let detail: Detail
    var body: some View {
        HStack(spacing: 0) {
            navigation.frame(width: 223)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(ScopeTheme.rail)
            Rectangle().fill(ScopeTheme.stroke).frame(width: 1)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(ScopeTheme.canvas)
        }
    }
}

struct WorkspaceNavigationStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        Row(label: configuration.label, pressed: configuration.isPressed, selected: selected)
    }

    private struct Row<Label: View>: View {
        let label: Label
        let pressed: Bool
        let selected: Bool
        @State private var hovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let frame = RoundedRectangle(cornerRadius: 7)
            label.padding(.horizontal, 8)
                .background(selected || hovered || pressed ? ScopeTheme.muted : .clear, in: frame)
                .overlay { if selected { frame.strokeBorder(ScopeTheme.stroke).allowsHitTesting(false) } }
                .contentShape(frame)
                .offset(y: pressed && !reduceMotion ? 0.5 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

struct ScopeToolButton: View {
    let title: String
    let icon: String
    var emphasized = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(emphasized ? ScopeTheme.ink : .secondary)
                .frame(width: 20, height: 32)
        }
        .buttonStyle(WorkspaceNavigationStyle(selected: emphasized))
        .help(L10n.text(title)).accessibilityLabel(L10n.text(title))
    }
}

struct WorkspaceAnalyzeButton: View {
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsArrow: Bool { hovered && enabled && !reduceMotion }

    var body: some View {
        Button(action: action) {
            Text("Analysieren").hidden().overlay {
                ZStack {
                    Text("Analysieren").opacity(showsArrow ? 0 : 1).offset(y: showsArrow ? -5 : 0)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .opacity(showsArrow ? 1 : 0).offset(x: showsArrow ? 0 : -6)
                }
                .clipped()
                .accessibilityHidden(true)
                .animation(.easeOut(duration: 0.18), value: showsArrow)
            }
        }
        .buttonStyle(ScopeControlStyle(primary: true))
        .onHover { hovered = $0 }
        .accessibilityLabel("Analysieren")
    }
}

struct WorkspaceGroupLabel: View {
    let title: String
    var body: some View {
        Text(L10n.text(title)).font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
    }
}

struct ScopeProgressTrack: View {
    let completed: Int
    let total: Int
    let isRunning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let fraction = total > 0 ? min(1, Double(completed) / Double(total)) : 0
            let filled = geometry.size.width * fraction
            let remainder = geometry.size.width - filled
            ZStack(alignment: .leading) {
                Capsule().fill(ScopeTheme.muted)
                Capsule().fill(ScopeTheme.accent).frame(width: filled)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: completed)
                if isRunning, completed < total {
                    if reduceMotion {
                        Capsule().fill(ScopeTheme.accent.opacity(0.35))
                            .frame(width: min(14, remainder)).offset(x: filled)
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 24)) { interval in
                            let time = interval.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5)
                            let pulse = 0.26 + 0.23 * (1 + sin(time * 2 * .pi / 1.5))
                            Capsule().fill(ScopeTheme.accent.opacity(pulse))
                                .frame(width: min(17, remainder)).offset(x: filled)
                        }
                    }
                }
            }
        }
        .frame(height: 5)
        .accessibilityLabel("Analysefortschritt")
        .accessibilityValue(L10n.format("%@ von %@ Modulen", String(completed), String(total)))
    }
}

struct ScopeOption<Value: Hashable>: Identifiable {
    let id: Value
    let title: String
    var detail: String? = nil
}

struct ScopeSelect<Value: Hashable>: View {
    let label: String
    let options: [ScopeOption<Value>]
    @Binding var selection: Value
    @State private var displayed = false
    @State private var filter = ""

    private var current: ScopeOption<Value>? { options.first { $0.id == selection } }
    private var visible: [ScopeOption<Value>] {
        let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? options : options.filter {
            $0.title.localizedCaseInsensitiveContains(term) || $0.detail?.localizedCaseInsensitiveContains(term) == true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkspaceGroupLabel(title: label)
            Button {
                filter = ""
                displayed.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(current?.title ?? L10n.text("Auswählen")).lineLimit(1)
                    Spacer(minLength: 3)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(ScopeControlStyle())
            .accessibilityLabel(L10n.text(label))
            .accessibilityValue(current?.title ?? "")
            .disabled(options.isEmpty)
            .popover(isPresented: $displayed, arrowEdge: .bottom) {
                VStack(spacing: 7) {
                    if options.count > 8 {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Filtern", text: $filter).textFieldStyle(.plain)
                        }
                        .padding(.horizontal, 8).scopeField()
                    }
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(visible) { option in
                                Button {
                                    selection = option.id
                                    displayed = false
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(option.title).font(.system(size: 12, weight: .medium))
                                                .lineLimit(1)
                                            if let detail = option.detail {
                                                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        if selection == option.id {
                                            Image(systemName: "checkmark").font(.caption2).foregroundStyle(ScopeTheme.accent)
                                        }
                                    }
                                    .padding(.vertical, 7)
                                }
                                .buttonStyle(WorkspaceNavigationStyle(selected: selection == option.id))
                            }
                            if visible.isEmpty {
                                Text("Keine Treffer").font(.caption).foregroundStyle(.secondary).padding(10)
                            }
                        }
                    }
                    .frame(maxHeight: 245)
                    .scrollIndicators(.never)
                }
                .padding(8)
                .frame(width: 290)
                .background(ScopeTheme.surface)
            }
        }
    }
}

struct ScopeSettings: View {
    @State private var router = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Einstellungen").font(.system(size: 15, weight: .semibold)).padding(.bottom, 8)
                tab("Technologien", icon: "cpu", selected: !router) { router = false }
                tab("OpenRouter", icon: "sparkles", selected: router) { router = true }
                Spacer()
            }
            .padding(13).frame(width: 168)
            .background(ScopeTheme.rail)
            Rectangle().fill(ScopeTheme.stroke).frame(width: 1)
            Group {
                if router { RouterSettings() } else { TechnologySettings() }
            }
            .frame(width: 520, height: 410)
            .background(ScopeTheme.canvas)
        }
        .tint(ScopeTheme.accent)
    }

    private func tab(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(L10n.text(title), systemImage: icon)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 32)
        }
        .buttonStyle(WorkspaceNavigationStyle(selected: selected))
    }
}
