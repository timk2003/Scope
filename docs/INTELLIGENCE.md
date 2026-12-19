# Intelligence Expansion in Scope 1.3

Scope uses the same bounded crawl and local history as earlier versions. An analysis stores the original sources and retrieval dates with the report. Earlier reports open without a storage migration. The expanded fields appear after a new analysis. JSON and PDF include the expanded findings.

## Sources and coverage

| Area | Evidence used | Limits |
| --- | --- | --- |
| People and contacts | First-party team, about, legal and contact pages, structured person and organization records, and links from an organization matched to its official domain on Wikidata. Sources go on individual roles and profile fields. | Namesakes alone do not link external records. Profile thumbnails are fetched only from the same origin when allowed. Inferred addresses, SMTP checks, personal IDs and private address fields are excluded. Explicit professional bios may be summarized by request. |
| Platforms | Existing technology evidence, publicly referenced script and stylesheet URLs, public theme headers, and signals already observed by optional WebKit. WordPress resource paths and theme headers, Shopify theme metadata and vendor integrations, Webflow IDs/forms and selected signals for Wix, Squarespace, Framer, Ghost, WooCommerce, Magento and Shopware. | A referenced plugin asset establishes that the site embeds it. It cannot establish the complete installed-plugin inventory. Cache-busting parameters are displayed as asset versions. Platform, theme and plugin versions require concrete version evidence. Unexposed stores, regions and apps may be missing. |
| Business | Product and offer metadata, headings and prices from sampled pricing pages, and published links for products and programs. Amount, currency, billing interval, range and regional scope are stored separately when documented. | Ambiguous bare currency symbols, client-rendered checkouts, taxes and undisclosed geographical prices are not inferred. |
| Finance and relationships | Published report links, first-party statements, structured ownership claims, exact-host Wikidata matches and reference URLs. Numeric Wikidata fields cover revenue, net income and employees. | A Wikidata amount remains a cited third-party claim. Unpublished periods and unmapped currencies are labeled. Funding rounds, valuations, investors, grants and acquisitions appear only where evidence is available. There is no comprehensive financial or company-ownership database. |
| Marketing | Linked channels, newsletters, referral and affiliate programs, and separately observed CRM and tracking resources. Apple lookup uses already linked app IDs when available and exposes the storefront country, rating and count when returned. | An observed tracking resource does not establish an active ad campaign. No automated Google Play scraping or authenticated platform crawling. |
| Competitive analysis | Explicit comparative claims, independently published mentions and evidence from two locally saved analyses. Company-published comparisons and named alternatives receive separate labels. | There is no automatic guarantee of an exhaustive competitor list or market-wide uniqueness. Published feature and price claims depend on the sampled pages. |
| Snapshot comparison | Two existing local reports from the same hostname (with optional `www.`) ordered by analysis date. Versions, prices, roles, press, relationships and SEO metadata retain their evidence. | A missing observation can result from sample coverage or unavailable pages. New sections are compared only when both reports contain Intelligence Expansion data. No background monitoring. |
| External research | GLEIF, Wikidata, Wikipedia, GDELT and accessible publisher pages. GitHub organization data requires both a link from the website and a matching company domain on the GitHub organization record. Apple Search/Lookup supplies public App Store data. | Requests honor the existing time, size, concurrency and robots limits. National registers without an integration remain manual source links. Restricted publishers, throttled services and unpublished information can leave gaps. |
| OpenRouter | Optional source-based summaries, business profiles, comparisons, press summaries and scoped person profiles. Sources are sent as structured untrusted data and the app only shows citation links for supplied IDs the model cited. | The API key check validates authentication via the provider without sending any report. A successful key check does not guarantee model capacity or permissions. Scope surfaces authentication, credit, availability, rate-limit and provider errors separately. |

Public source documentation: [Schema.org Person](https://schema.org/Person), [Schema.org Offer](https://schema.org/Offer), [Wikidata data access](https://www.wikidata.org/wiki/Wikidata:Data_access/en), [GitHub organizations API](https://docs.github.com/en/rest/orgs/orgs), [Apple Search and Lookup](https://performance-partners.apple.com/search-api), [WordPress theme metadata](https://developer.wordpress.org/themes/core-concepts/main-stylesheet/), [Shopify Markets](https://shopify.dev/docs/storefronts/themes/markets), [OpenRouter current key endpoint](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-api-key).

## Verification

Run the deterministic verifier from the project root. Add the optional local-build regression when a compiled FellAkte checkout is available.

```sh
xcodebuild -project Scope.xcodeproj -scheme ScopeVerify -derivedDataPath .build/verify build
.build/verify/Build/Products/Debug/ScopeVerify --self-test
.build/verify/Build/Products/Debug/ScopeVerify --fellakte-build /path/to/fellakte/.next
.build/verify/Build/Products/Debug/ScopeVerify --technologies --intelligence \
  https://fellakte.de https://wordpress.org/news/ https://www.allbirds.com/ https://webflow.com/
```

### Release verification

Scope's static analyzers were exercised against publicly downloaded HTML from four different live sites. The samples were replayed locally to isolate extraction from the native live network path.

| Reference | Observed findings |
| --- | --- |
| [FellAkte](https://fellakte.de/) | Next.js, an explicitly named founder, published business contacts, EUR pricing and sourced organization relationships. A shared Shopify asset referenced by the site did not count as a Shopify storefront. |
| [WordPress News](https://wordpress.org/news/) | WordPress `7.3-alpha-66084`, publicly referenced `wporg-news-2021` theme resources and a Jetpack plugin resource. |
| [Allbirds](https://www.allbirds.com/) | Shopify theme metadata including version `1.231.12`, declared storefront locales and Shopify Shop Pay. |
| [Webflow](https://webflow.com/) | Webflow site and page identifiers and the page's declared Webflow domain. |

The separate FellAkte regression uses actual compiled HTML and assets to check framework and CSS versions as well as local business evidence. The native URLSession live run in this build environment failed to resolve the four domains. The HTML replay does not validate WebKit runtime, local DNS, network timing or negotiated protocols. OpenRouter authentication and chat require an account key and were not exercised end to end here.
