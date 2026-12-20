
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

![Scope – Website & Company Intelligence](docs/assets/showcase-image.png)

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

Download the universal DMG from [GitHub Releases](https://github.com/timk2003/Scope/releases), open it and drag **Scope.app** into **Applications**. Public DMGs are built with Developer ID signing and Apple notarization. CI builds are ad hoc signed test artifacts. See the [release guide](docs/RELEASING.md).

Scope follows your macOS app language. Select German or English
for Scope under **System Settings → General → Language & Region
→ Applications**, then reopen it.

The selected language applies to the interface, report labels,
PDFs and optional AI output. Quotes and original source text
retain their source language. JSON uses the same keys in both
languages.

## What Scope can find

| Area | Findings |
| --- | --- |
| Technologies | Frameworks, analytics, fonts, hosting and other technologies with confidence, versions and source evidence. Open **Platform details** for observed WordPress themes and plugins, Shopify apps and storefront signals, and Webflow site details. Other supported platforms show public signals where available. See [technology detection](TECHNOLOGY.md). |
| SEO & keywords | Titles, canonicals, headings, structured data, image alt text, robots.txt, sitemaps and status checks for sampled internal links. German and English keywords come from editorial content and are shown separately. |
| Company | Company details, public professional profiles and business contacts. See published products and features, prices with billing intervals and currencies, financial evidence, parent companies, brands and partners where sources support them. |
| Infrastructure | DNS, hosting and network information, domain registration, certificate transparency, TLS details and publicly visible email configuration. |
| Digital footprint | Social profiles, apps, review listings and public channels such as newsletters and partner programs. See observed CRM and tracking tools alongside published channel links. App Store ratings include the storefront and rating count when available. |
| Security | Passive observations of TLS, security headers, cookie attributes and publicly documented email settings. |
| Deep research | Company sources and public records from services including GLEIF, Wikidata, Wikipedia, GitHub and GDELT. Read cited press excerpts, review leads and distinguish companies named as competitors from alternatives and first-party comparisons. |

## Work with your findings

- Open a finding to inspect its source, retrieval date and confidence. Contact cards offer copy, email and phone actions where available.
- Save and favorite profiles, revisit the local analysis history, and export a report as PDF or JSON.
- Compare two companies across products, prices, marketing, technology and SEO. For the same website, compare two saved analyses to see changes to observed versions, prices, people, relationships and metadata.

See the [source and coverage guide](docs/INTELLIGENCE.md) for what Scope can substantiate and where results may be incomplete.

## Privacy & data quality

Scope honors robots.txt for additional requests, uses a limited
sample and applies time, size and concurrency limits.

It does not report guessed rankings, traffic, search volumes
or vulnerabilities. External sources can redact information,
rate-limit requests or be unavailable.

Each result retains its source where available. A missing or changed observation can reflect sample coverage or a source that is temporarily unavailable.

## Optional AI integration

Add an OpenRouter key in **Settings → OpenRouter** and use **Verify API key** to check authentication. Scope stores the key in the macOS Keychain. Free models are shown by default. Paid models require opt-in.

Request an executive summary, a professional profile, a business or competitor comparison, a press summary, or a follow-up question. Scope sends selected public evidence and your question when you start an AI request. The response and any citations appear separately from collected findings.

## Build and verify

Open `Scope.xcodeproj` in Xcode 27.2 and run the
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

The self-test covers all seven modules, including contact and identity matching, WordPress, Shopify and Webflow signals, price changes, OpenRouter responses, local storage and exports.

To analyze public reference sites from the command line:

~~~sh
.build/verify/Build/Products/Debug/ScopeVerify --technologies --intelligence \
  https://fellakte.de https://wordpress.org/news/ https://www.allbirds.com/ https://webflow.com/
~~~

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
