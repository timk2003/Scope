import Foundation
import WebKit

/// The browser only observes one top-level page. It has no shared website store or automation.
@MainActor
final class BrowserTechnologyScan: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let target: URL
    private let robots: Robots
    private let paths: [String]
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<BrowserOutcome, Never>?
    private var timeout: Task<Void, Never>?
    private var settle: Task<Void, Never>?
    private var temporaryStore: URL?
    private var started = false
    private var loadingCompleted = false

    init(url: URL, robots: Robots, fingerprints: [Fingerprint]) {
        target = url
        self.robots = robots
        let paths = fingerprints.flatMap(\.signals).map(\.field).filter { $0.hasPrefix("global:") }
            .map { String($0.dropFirst(7)) }
        self.paths = Array(Set(paths.filter {
            $0.count <= 100 && $0.range(of: #"^[\w$]+(?:\.[\w$]+){0,5}$"#, options: .regularExpression) != nil
        })).sorted()
    }

    func run() async -> BrowserOutcome {
        guard robots.allows(target) else { return .unavailable("robots.txt begrenzt den zusätzlichen Browserabruf.") }
        guard !Task.isCancelled else { return .unavailable("Laufzeitanalyse abgebrochen.") }
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { wait in
                continuation = wait
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(9)) } catch { return }
                    self?.finish(.unavailable("WebKit hat innerhalb von neun Sekunden keinen auswertbaren Snapshot geliefert."))
                }
                configure()
            }
        }, onCancel: { [weak self] in
            Task { @MainActor in self?.finish(.unavailable("Laufzeitanalyse abgebrochen.")) }
        })
    }

    private func configure() {
        let directory = FileManager.default.temporaryDirectory.appending(path: "scope-webkit-\(UUID().uuidString)")
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false) }
        catch { finish(.unavailable("Temporäre WebKit-Regeln konnten nicht vorbereitet werden.")); return }
        temporaryStore = directory
        let store = WKContentRuleListStore(url: directory)!
        // A page may load public scripts/styles, but telemetry APIs and posts are blocked.
        let rules = #"""
        [
          {"trigger":{"url-filter":".*"},"action":{"type":"block-cookies"}},
          {"trigger":{"url-filter":".*","resource-type":["raw","media","popup"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":".*","load-type":["third-party"],"resource-type":["document","image"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://localhost[/:]"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://[^/]*[.]localhost[/:]"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://[^/]*[.]local[/:]"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://[^/]*[.]internal[/:]"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://[0-9.]+[/:]"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://\\["},"action":{"type":"block"}}
        ]
        """#
        store.compileContentRuleList(forIdentifier: "ScopeReadOnly", encodedContentRuleList: rules) { [weak self] list, _ in
            Task { @MainActor in
                guard let self, self.continuation != nil else { return }
                guard let list else { self.finish(.unavailable("WebKit konnte die Regeln für den isolierten Abruf nicht laden.")); return }
                self.load(using: list)
            }
        }
    }

    private func load(using rules: WKContentRuleList) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.userContentController.add(rules)
        config.userContentController.addUserScript(WKUserScript(
            source: Self.preventInteractions, injectionTime: .atDocumentStart, forMainFrameOnly: false
        ))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1100, height: 720), configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        webView = view
        view.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8))
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let frame = action.targetFrame, frame.isMainFrame,
              let url = action.request.url, sameOrigin(url, target), robots.allows(url),
              (action.request.httpMethod ?? "GET") == "GET", action.navigationType == .other,
              !loadingCompleted, !started else { return .cancel }
        started = true
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame, response.canShowMIMEType,
              let http = response.response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let url = http.url, sameOrigin(url, target), robots.allows(url),
              http.mimeType?.lowercased().contains("html") == true else { return .cancel }
        return .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadingCompleted = true
        settle?.cancel()
        settle = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
            self?.capture()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finish(.unavailable("WebKit-Abruf fehlgeschlagen: " + error.localizedDescription))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finish(.unavailable("WebKit-Abruf fehlgeschlagen: " + error.localizedDescription))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.unavailable("Der WebKit-Prozess wurde beendet."))
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping @MainActor @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {}

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool { false }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? { nil }

    private func capture() {
        webView?.callAsyncJavaScript(Self.captureScript, arguments: ["scopePaths": paths], in: nil, in: .page) { [weak self] result in
            guard let self, self.continuation != nil else { return }
            switch result {
            case .success(let raw):
                guard let text = raw as? String, text.utf8.count <= 290_000,
                      let snapshot = try? JSONDecoder().decode(BrowserSnapshot.self, from: Data(text.utf8)),
                      let final = self.webView?.url, sameOrigin(final, self.target) else {
                    self.finish(.unavailable("Der WebKit-Snapshot war nicht auswertbar."))
                    return
                }
                self.finish(.observed(snapshot, Source(name: "WebKit-Laufzeit", url: TechnologyAnalyzer.publicEvidenceURL(final) ?? final)))
            case .failure:
                self.finish(.unavailable("Der JavaScript-Snapshot konnte nicht gelesen werden."))
            }
        }
    }

    private func finish(_ outcome: BrowserOutcome) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        settle?.cancel()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.stopLoading()
        webView = nil
        if let temporaryStore { try? FileManager.default.removeItem(at: temporaryStore) }
        continuation.resume(returning: outcome)
    }

    private static let preventInteractions = #"""
    (() => {
      window.addEventListener("submit", e => { e.preventDefault(); e.stopImmediatePropagation() }, true);
      try { Object.defineProperty(HTMLFormElement.prototype, "submit", { value() {}, writable: false }); } catch (_) {}
      try { Object.defineProperty(HTMLFormElement.prototype, "requestSubmit", { value() {}, writable: false }); } catch (_) {}
      try { Object.defineProperty(navigator, "sendBeacon", { value: () => false }); } catch (_) {}
      for (const key of ["WebSocket", "WebTransport", "RTCPeerConnection", "webkitRTCPeerConnection"]) {
        try { Object.defineProperty(window, key, { value: undefined, configurable: false }); } catch (_) {}
      }
    })();
    """#

    private static let captureScript = #"""
    return (() => {
      const paths = scopePaths, globals = Object.create(null);
      const descriptors = Object.getOwnPropertyDescriptor;
      const cleanURL = raw => {
        try {
          const u = new URL(raw, document.baseURI);
          if (!["http:", "https:"].includes(u.protocol) || u.username || u.password) return "";
          for (const key of [...u.searchParams.keys()]) {
            if (!["v","ver","version","family"].includes(key.toLowerCase())) u.searchParams.delete(key);
          }
          u.hash = "";
          return u.href.slice(0, 620);
        } catch (_) { return ""; }
      };
      for (const path of paths) {
        try {
          let current = window;
          for (const key of path.split(".")) {
            if (current == null) break;
            const property = descriptors(current, key);
            current = property && "value" in property ? property.value : undefined;
          }
          if (current === undefined || current === null || current === false) continue;
          if ((typeof current === "string" || typeof current === "number") &&
              /^[0-9]{1,6}(?:.[0-9]{1,6}){1,3}(?:[-+][a-z0-9.+-]{1,64})?$/i.test(String(current))) {
            globals[path] = String(current);
          } else if (typeof current === "object" || typeof current === "function" || current === true) {
            globals[path] = "present";
          }
        } catch (_) {}
      }
      const structural = [];
      const tags = document.querySelectorAll("meta[property], meta[name], svg, svg use, astro-island, iconify-icon, [data-v-app], [ng-version], [data-reactroot], [data-sveltekit-preload-data], [data-wf-site], [hx-get], [hx-post], [x-data], img[fetchpriority], link[fetchpriority], script[fetchpriority]");
      const escape = s => String(s).slice(0, 150).replace(/[<>"&]/g, "");
      for (const node of Array.from(tags).slice(0, 950)) {
        const attrs = [];
        for (const key of ["class","id","property","name","fetchpriority","ng-version","data-testid","data-v-app","data-reactroot","data-sveltekit-preload-data","data-wf-site","data-lucide","data-icon"]) {
          if (node.hasAttribute(key)) attrs.push(key + '="' + escape(node.getAttribute(key)) + '"');
        }
        for (const key of ["hx-get", "hx-post", "x-data"]) if (node.hasAttribute(key)) attrs.push(key + '=""');
        structural.push("<" + node.localName + " " + attrs.join(" ") + ">");
      }
      const candidates = document.querySelectorAll('script[src], link[rel="stylesheet"], link[rel="modulepreload"], link[rel="preload"]');
      const resources = Array.from(candidates).slice(0, 230).map(el => cleanURL(el.src || el.href)).filter(Boolean);
      const timings = performance.getEntriesByType("resource").slice(0, 180).map(row => ({
        url: cleanURL(row.name), kind: String(row.initiatorType || ""), proto: String(row.nextHopProtocol || "")
      })).filter(row => row.url);
      const nav = performance.getEntriesByType("navigation")[0];
      const styles = Array.from(document.querySelectorAll("style")).slice(0, 24)
        .map(node => String(node.textContent || "").slice(0, 4000)).join("\n").slice(0, 25000);
      return JSON.stringify({dom: structural.join("\n").slice(0, 55000), globals,
        resources: [...new Set(resources)].slice(0, 120), timings: timings.slice(0, 120),
        protocolName: nav ? nav.nextHopProtocol : null, styles});
    })();
    """#
}
