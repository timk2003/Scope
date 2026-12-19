import Foundation
import Security
import Darwin

struct Certificate: Sendable {
    let subject: String?
    let issuer: String?
    let validFrom: Date?
    let validTo: Date?
    let trusted: Bool
}

struct HTTPPage: Sendable {
    let url: URL
    let status: Int
    let headers: [String: String]
    let body: Data
    let truncated: Bool
    let seconds: Double
    let date: Date
    let redirects: [URL]
    let certificate: Certificate?
    let transport: String?
    let encoding: String?

    var source: Source { Source(name: "HTTP-Antwort", url: url, retrievedAt: date) }
    var text: String {
        if let encoding {
            let cf = CFStringConvertIANACharSetNameToEncoding(encoding as CFString)
            if cf != kCFStringEncodingInvalidId,
               let value = String(data: body, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
                return value
            }
        }
        return String(data: body, encoding: .utf8) ?? String(data: body, encoding: .windowsCP1252) ?? ""
    }

    var successful: Bool { (200..<300).contains(status) }

    func json<T: Decodable>(_ type: T.Type) throws -> T {
        guard successful else { throw AnalysisError.status(status) }
        guard !truncated else { throw AnalysisError.tooLarge }
        return try JSONDecoder().decode(type, from: body)
    }

    func cookieAttributes() -> [(name: String, attributes: [String])] {
        let raw = headers["set-cookie"] ?? ""
        let separator = try! NSRegularExpression(pattern: #",\s*(?=[^\s=;,]+\s*=)"#)
        let separated = separator.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "\n")
        return separated.split(separator: "\n").compactMap { cookie in
            let parts = cookie.split(separator: ";").map { String($0).cleaned }
            guard let name = parts.first?.split(separator: "=", maxSplits: 1).first, !name.isEmpty else { return nil }
            return (String(name), Array(parts.dropFirst()))
        }
    }
}

private actor RequestBudget {
    private var remaining: Int
    private var available = 5
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { remaining = limit }

    func acquire() async throws {
        try Task.checkCancellation()
        guard remaining > 0 else { throw URLError(.resourceUnavailable) }
        remaining -= 1
        if available > 0 {
            available -= 1
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    func release() {
        if waiters.isEmpty { available += 1 }
        else { waiters.removeFirst().resume() }
    }
}

struct HTTP: Sendable {
    private let budget: RequestBudget

    private let protocolClasses: [AnyClass]?

    init(limit: Int = 64, protocolClasses: [AnyClass]? = nil) {
        budget = RequestBudget(limit: limit)
        self.protocolClasses = protocolClasses
    }

    func fetch(_ url: URL, maxBytes: Int = 750_000, method: String = "GET",
               within allowedOrigin: URL? = nil, pathAllowed: (@Sendable (URL) -> Bool)? = nil,
               timeout: TimeInterval = 10) async throws -> HTTPPage {
        guard isPublicWebURL(url), pathAllowed?(url) ?? true else { throw AnalysisError.invalidURL }
        try await budget.acquire()
        do {
            try Task.checkCancellation()
            let result = try await RequestTransfer(within: allowedOrigin, pathAllowed: pathAllowed, limit: maxBytes)
                .perform(url, method: method, timeout: timeout, protocolClasses: protocolClasses)
            await budget.release()
            return result
        } catch {
            await budget.release()
            throw error
        }
    }
}

private func isPublicWebURL(_ url: URL) -> Bool {
    guard isWebURL(url), let host = url.host()?.lowercased(), host.contains("."),
          !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), !host.hasSuffix(".internal"),
          url.port == nil || url.port == 80 || url.port == 443 else { return false }
    var ipv4 = in_addr()
    return inet_aton(host, &ipv4) == 0
}

private final class RequestTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    // All delegate callbacks are delivered on one serial operation queue.
    private let allowedOrigin: URL?
    private let pathAllowed: (@Sendable (URL) -> Bool)?
    private let limit: Int
    private let lock = NSLock()
    private var running: URLSessionDataTask?
    private var cancelled = false
    private var continuation: CheckedContinuation<HTTPPage, Error>?
    private var response: HTTPURLResponse?
    private var body = Data()
    private var redirects: [URL] = []
    private var blockedRedirect = false
    private var truncated = false
    private var certificates: [String: Certificate] = [:]
    private var transport: String?
    private var start = Date()

    init(within allowedOrigin: URL?, pathAllowed: (@Sendable (URL) -> Bool)?, limit: Int) {
        self.allowedOrigin = allowedOrigin
        self.pathAllowed = pathAllowed
        self.limit = limit
    }

    func perform(_ url: URL, method: String, timeout: TimeInterval, protocolClasses: [AnyClass]?) async throws -> HTTPPage {
        let configuration = URLSessionConfiguration.ephemeral
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 2
        configuration.httpAdditionalHeaders = ["User-Agent": "Scope/1.0"]
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }

        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                var request = URLRequest(url: url)
                request.httpMethod = method
                let task = session.dataTask(with: request)
                lock.withLock {
                    if cancelled {
                        continuation.resume(throwing: CancellationError())
                        task.cancel()
                    } else {
                        self.continuation = continuation
                        running = task
                        task.resume()
                    }
                }
            }
        }, onCancel: {
            self.lock.withLock {
                self.cancelled = true
                self.running?.cancel()
            }
        })
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        self.response = response as? HTTPURLResponse
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let room = limit - body.count
        body.append(data.prefix(room))
        if data.count > room {
            truncated = true
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, isPublicWebURL(url), redirects.count < 5,
              allowedOrigin.map({ sameOrigin($0, url) }) ?? true, pathAllowed?(url) ?? true else {
            blockedRedirect = true
            completionHandler(nil)
            return
        }
        redirects.append(url)
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust,
           let certificate = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first {
            let trusted = SecTrustEvaluateWithError(trust, nil)
            let keys = [kSecOIDX509V1IssuerName, kSecOIDX509V1ValidityNotBefore, kSecOIDX509V1ValidityNotAfter]
            let values = SecCertificateCopyValues(certificate, keys as CFArray, nil) as? [String: [String: Any]]
            func value(_ key: CFString) -> Any? { values?[key as String]?[kSecPropertyKeyValue as String] }
            func date(_ key: CFString) -> Date? {
                if let date = value(key) as? Date { return date }
                return (value(key) as? NSNumber).map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
            }
            let issuer = (value(kSecOIDX509V1IssuerName) as? [[String: Any]])?
                .compactMap { $0[kSecPropertyKeyValue as String] as? String }.joined(separator: ", ")
            certificates[challenge.protectionSpace.host.lowercased()] = Certificate(
                subject: SecCertificateCopySubjectSummary(certificate) as String?, issuer: issuer,
                validFrom: date(kSecOIDX509V1ValidityNotBefore), validTo: date(kSecOIDX509V1ValidityNotAfter),
                trusted: trusted
            )
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        if let last = metrics.transactionMetrics.last {
            let tls = last.negotiatedTLSProtocolVersion.map {
                switch $0 {
                case .TLSv12: "TLS 1.2"
                case .TLSv13: "TLS 1.3"
                case .TLSv10: "TLS 1.0"
                case .TLSv11: "TLS 1.1"
                default: "TLS"
                }
            }
            let components = [last.networkProtocolName, tls].compactMap { $0 }
            if !components.isEmpty { transport = components.joined(separator: " · ") }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, cancelled) = lock.withLock {
            let continuation = self.continuation
            self.continuation = nil
            running = nil
            return (continuation, self.cancelled)
        }
        guard let continuation else { return }
        if cancelled { continuation.resume(throwing: CancellationError()); return }
        if blockedRedirect { continuation.resume(throwing: AnalysisError.redirects); return }
        if let error, !truncated { continuation.resume(throwing: error); return }
        guard let response, let url = response.url else {
            continuation.resume(throwing: AnalysisError.invalidResponse)
            return
        }
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        continuation.resume(returning: HTTPPage(url: url, status: response.statusCode, headers: headers, body: body,
                                                truncated: truncated, seconds: Date().timeIntervalSince(start), date: .now,
                                                redirects: redirects, certificate: certificates[url.host()?.lowercased() ?? ""],
                                                transport: transport, encoding: response.textEncodingName))
    }
}
