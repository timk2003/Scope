
<p align="center">
  <img src="docs/assets/scope.webp" width="128" alt="Scope Logo">
</p>

<h1 align="center">Scope</h1>

<p align="center">
  <strong>One URL. The bigger picture.</strong>
</p>

<p align="center">
  Open-source website and company intelligence for macOS.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-1f1f1f?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-1f1f1f?logo=swift&logoColor=FF3030" alt="Swift">
  <img src="https://img.shields.io/badge/License-MIT-1f1f1f" alt="MIT License">
  <img src="https://img.shields.io/badge/Architecture-Local--first-1f1f1f" alt="Local-first">
</p>

<p align="center">
  <a href="docs/README.de.md">Deutsch</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

---

## Overview

Scope is a native macOS app for researching websites and the
companies behind them. Enter a URL to discover technologies,
SEO insights, company information, digital footprints, and more.

Scope runs on macOS 14 or later on Apple Silicon and Intel.
Analyses, history, saved profiles and favorites stay on your Mac.
Standard analysis uses public sources and works without an
account or API key.

- Native macOS experience
- Free and open source
- Local-first architecture
- No mandatory accounts or API keys
- Transparent, source-backed findings
- Optional AI-powered analysis via OpenRouter

## Install

Open the release DMG and drag **Scope.app** into **Applications**.

Builds made without an Apple Developer ID are ad hoc signed.
Gatekeeper can block them after downloading. The
[release guide](docs/RELEASING.md) describes how to sign
and notarize a public download.

Scope follows your macOS app language. Select German or English
for Scope under **System Settings → General → Language & Region
→ Applications**, then reopen it.

The selected language applies to the interface, report labels,
PDFs and optional AI output. Quotes and original source text
retain their source language. JSON uses the same keys in both
languages.

## Intelligence modules

| Module | Public data and signals |
| --- | --- |
| Technologies | Local fingerprint catalog, HTTP headers, HTML, linked assets, DNS, and optional temporary WebKit runtime analysis. Supports evidence, observed versions and a separate indication of advertised versus negotiated HTTP/3. See [technology detection](TECHNOLOGY.md). |
| SEO & keywords | robots.txt, sitemap, metadata, headings, link checks, images, and keywords from editorial content in a bounded crawl. Keywords are grouped by content language. |
| Company | Legal, about and contact pages, JSON-LD, the GLEIF LEI register and linked open company data. |
| Infrastructure | Google Public DNS, IANA RDAP bootstrap and the relevant registry, RIPEstat, crt.sh, and TLS details from the observed connection. |
| Digital footprint | Website links and public profiles, with enrichment from Wikidata, Apple iTunes Search and the Wayback availability API. |
| Security | Passive observations of TLS, security headers, cookie attributes and publicly documented email settings. |
| Deep research | Company sources, Wikidata, selected Wikipedia extracts, GDELT search results and short excerpts from accessible press articles. Findings carry source links and confidence labels. |

## Privacy & data quality

Scope honors robots.txt for additional requests, uses a limited
sample and applies time, size and concurrency limits.

It does not report guessed rankings, traffic, search volumes
or vulnerabilities. External sources can redact information,
rate-limit requests or be unavailable.

The [German documentation](docs/README.de.md) lists the
individual sources and coverage limits.

## Optional AI integration

OpenRouter is entirely optional.

Its key is stored in the macOS Keychain. Scope sends selected
public findings and any question you enter only when you
request AI analysis.

AI output appears separately from collected findings.
Paid models require opt-in.

## Build and verify

Open `Scope.xcodeproj` in Xcode 16 or later and run the
**Scope** scheme.

There are no Swift package dependencies. The committed Xcode
project can be regenerated with XcodeGen when `project.yml`
or the file layout changes.

Run from the repository root:

```sh
xcodebuild -project Scope.xcodeproj -scheme ScopeVerify \
  -derivedDataPath .build/verify build

.build/verify/Build/Products/Debug/ScopeVerify --self-test

./scripts/build_dmg.sh
```

The self-test exercises all seven modules with deterministic
fixtures, saved reports, PDF and JSON output, HTTP request
limits and technology regressions.

For an optional live comparison:

```sh
.build/verify/Build/Products/Debug/ScopeVerify --technologies \
  https://fellakte.de https://www.apple.com/ https://www.wikipedia.org/
```

## Contributing

Contributions, feedback, fingerprints and improvements are
welcome. See the [contribution guidelines](CONTRIBUTING.md)
to get started.

## License

Scope is released under the [MIT License](LICENSE).

The imported RetireJS fingerprint subset and Lucide glyphs
retain their original licenses. See
[third-party notices](Resources/Notices/Fingerprint-Attribution.txt).

---

<p align="center">
  <strong>Scope</strong><br>
  Built for the curious.<br>
  An open-source project by
  <a href="https://github.com/timk2003">Tim Krisch</a>.
</p>