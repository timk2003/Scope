import AppKit
import SwiftUI
import SwiftData

@main
struct ScopeApp: App {
    private let container: Result<ModelContainer, Error>

    init() {
        container = Result {
            let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true).appending(path: "Scope")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let schema = Schema([SavedAnalysis.self])
            let configuration = ModelConfiguration(schema: schema, url: folder.appending(path: "Scope.store"),
                                                   cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: [configuration])
        }
    }

    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let container):
                WorkspaceView()
                    .modelContainer(container)
                    .tint(ScopeTheme.accent)
                    .frame(minWidth: 910, minHeight: 575)
            case .failure(let error):
                ContentUnavailableView("Lokaler Speicher nicht verfügbar", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(error.localizedDescription))
                    .frame(minWidth: 550, minHeight: 320)
            }
        }
        .defaultSize(width: 1190, height: 770)
        .windowStyle(.hiddenTitleBar)

        Settings { ScopeSettings() }
    }
}

@MainActor
@Observable
final class WorkspaceState {
    var input = ""
    var area: Area = .overview
    var report: Report?
    var stages: [Area: Stage] = [:]
    var error: String?
    var task: Task<Void, Never>?
    private var runID: UUID?

    var busy: Bool { task != nil }

    func launch(_ address: String, onFinish: @escaping @MainActor (Report) throws -> Void) {
        guard task == nil else { return }
        let url: URL
        let fingerprints: [Fingerprint]
        do {
            url = try webURL(address)
            guard let resource = Bundle.main.url(forResource: "fingerprints", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            fingerprints = try JSONDecoder().decode([Fingerprint].self, from: Data(contentsOf: resource))
        } catch { self.error = error.localizedDescription; return }
        error = nil
        input = url.absoluteString
        area = .overview
        stages = Dictionary(uniqueKeysWithValues: Area.allCases.map { ($0, .waiting) })
        let id = UUID()
        runID = id
        task = Task { [weak self] in
            defer {
                if self?.runID == id { self?.task = nil; self?.runID = nil }
            }
            do {
                let enabled = UserDefaults.standard.object(forKey: "technology.browserEnabled") as? Bool ?? true
                var engine = Engine(fingerprints: fingerprints)
                if enabled {
                    engine.browser = { url, robots, rules in
                        await BrowserTechnologyScan(url: url, robots: robots, fingerprints: rules).run()
                    }
                }
                let result = try await engine.analyze(url) { [weak self] area, stage in
                    await self?.update(area, stage, id: id)
                }
                try Task.checkCancellation()
                guard self?.runID == id else { return }
                self?.report = result
                try onFinish(result)
            } catch is CancellationError {
                return
            } catch {
                if self?.runID == id { self?.error = error.localizedDescription }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        runID = nil
        stages = [:]
    }

    private func update(_ area: Area, _ stage: Stage, id: UUID) {
        if runID == id { stages[area] = stage }
    }
}
