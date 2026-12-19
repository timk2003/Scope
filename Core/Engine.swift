import Foundation

enum Stage: String, Sendable {
    case waiting = "Wartet"
    case running = "Läuft"
    case complete = "Abgeschlossen"
    case limited = "Teilweise verfügbar"
}

struct Engine: Sendable {
    let fingerprints: [Fingerprint]
    var browser: (@Sendable (URL, Robots, [Fingerprint]) async -> BrowserOutcome)? = nil

    func analyze(_ input: URL, http: HTTP = HTTP(), progress: @escaping @Sendable (Area, Stage) async -> Void = { _, _ in }) async throws -> Report {
        await progress(.overview, .running)
        let site = try await Site.start(input, http: http)
        try Task.checkCancellation()
        await progress(.overview, .complete)

        return try await withThrowingTaskGroup(of: [Area: [Finding]].self) { group in
            async let icon = SiteIcon.fetch(from: site, http: http)
            let infrastructureTask = Task {
                await progress(.infrastructure, .running)
                return await InfrastructureAnalyzer.analyze(site.home, http: http)
            }
            defer { infrastructureTask.cancel() }
            group.addTask {
                await progress(.security, .running)
                let infrastructure = await infrastructureTask.value
                await progress(.infrastructure, stage(infrastructure.rows))
                let security = SecurityAnalyzer.analyze(site.home, mail: infrastructure.mail)
                await progress(.security, stage(security))
                return [.infrastructure: infrastructure.rows, .security: security]
            }
            let crawl = Task {
                await progress(.seo, .running)
                var discovered = site
                await discovered.discover(using: http)
                return discovered
            }
            defer { crawl.cancel() }
            group.addTask {
                await progress(.technology, .running)
                async let assets = TechnologyAnalyzer.sampleAssets(from: site, http: http)
                async let runtime = browser?(site.home.http.url, site.robots, fingerprints) ?? .disabled
                let outcome = await runtime
                var sampled = await assets
                if case .observed(let snapshot, _) = outcome {
                    sampled += await TechnologyAnalyzer.sampleDynamicAssets(snapshot, excluding: sampled, site: site, http: http)
                }
                let pages = await crawl.value.pages
                let dns = await infrastructureTask.value.rows
                try Task.checkCancellation()
                let technology = TechnologyAnalyzer.analyze(pages, fingerprints: fingerprints, assets: sampled, dns: dns, browser: outcome)
                await progress(.technology, stage(technology))
                return [.technology: technology]
            }
            group.addTask {
                let site = await crawl.value
                try Task.checkCancellation()
                let seoRows = SEOAnalyzer.analyze(site)
                await progress(.seo, stage(seoRows))
                await progress(.company, .running)
                await progress(.research, .running)
                let profile = CompanyAnalyzer.analyze(site.pages)
                let local = ResearchAnalyzer.local(site.pages)
                let homepage = site.home
                async let registered = RegistryAnalyzer.analyze(profile, home: homepage, http: http)
                let evidence = await ResearchAnalyzer.external(pages: site.pages, facts: profile, http: http)
                try Task.checkCancellation()
                let name = profile.first { $0.title == "Unternehmensname" && $0.confidence != .conflicting }?.value
                    ?? site.home.meta("og:site_name") ?? registrableHint(site.home.http.url.host() ?? "")
                let research = ResearchAnalyzer.complete(local, evidence.research, home: site.home, name: name)
                await progress(.research, stage(research))
                let company = await CompanyAnalyzer.complete(profile + evidence.company + registered, home: homepage, research: research)
                await progress(.company, stage(company))
                await progress(.footprint, .running)
                let footprint = await FootprintAnalyzer.analyze(site.pages, evidence: evidence, facts: company, http: http)
                await progress(.footprint, stage(footprint))
                return [.seo: seoRows, .company: company, .footprint: footprint, .research: research]
            }
            var sections: [Area: [Finding]] = [:]
            do {
                try await withTaskCancellationHandler {
                    for try await rows in group { sections.merge(rows) { _, rhs in rhs } }
                } onCancel: {
                    crawl.cancel()
                    infrastructureTask.cancel()
                }
            } catch {
                crawl.cancel()
                infrastructureTask.cancel()
                throw error
            }
            try Task.checkCancellation()
            return await Report(input: input, finalURL: site.home.http.url,
                                title: site.home.title, modules: sections, siteIcon: icon)
        }
    }

    private func stage(_ findings: [Finding]) -> Stage {
        findings.isEmpty || findings.contains(where: { $0.confidence == .unavailable }) ? .limited : .complete
    }
}
