# Technology Detection in Scope

Scope enthält **561 Technologieregeln** und 1.895 Signaturen. Die Oberfläche gruppiert Treffer in 20 Kategorien. Mehrfachkategorien sind Teil desselben Befunds, sodass Übersichten, Vergleich und Export eine Technologie nur einmal zählen.

## Erkennung und Grenzen

- Der statische Abruf untersucht Header, Meta-Tags, HTML, Cookie-Namen, verlinkte Ressourcen und DNS-Befunde. Scope untersucht bis zu drei Stylesheets und acht priorisierte Skripte der Startseite. Hinzu kommen bis zu drei beobachtete JavaScript- oder CSS-Ressourcen und zwei in Skripten referenzierte Lizenzdateien vom selben Ursprung. Große Antworten werden begrenzt. URL-, DNS- und Header-Belege behalten ihre konkrete Quelle.
- Die zuschaltbare Laufzeitanalyse lädt dieselbe Startseite einmal in einem isolierten, nicht persistenten WKWebView. Sie beobachtet bis zu neun Sekunden lang ausgewählte DOM-Merkmale, SVG-Klassen, nachgeladene Skripte und Stylesheets, Resource Timing und einen vorab definierten Satz öffentlicher JavaScript-Globals. Cookies werden vor dem Versand entfernt. Scope sperrt Formulare, Folgennavigationen, Medienzugriff, Pop-ups und WebKit-Anfragen des Typs Raw. Reguläre öffentliche Ressourcen dürfen laden. JavaScript-Globals werden über vorhandene Dateneigenschaften gelesen. Der Abruf kann Inhalte verpassen, die erst nach Einwilligung, Interaktion oder späterem Nachladen erscheinen. [Apple zu nicht persistenten WebKit-Datenspeichern](https://developer.apple.com/documentation/webkit/wkwebsitedatastore)
- Signalstärke ist ein heuristischer Wert. Wiederholungen einer Quelle oder eines Kanals erhöhen sie nicht. Unabhängige Kanäle können sie erhöhen. Regeln können Mindeststärke, mehrere Belegkanäle, explizite Voraussetzungen und abgeleitete Technologien festlegen. Beispielsweise ergibt Next.js einen abgeleiteten React-Befund, bis ein direktes React-Signal vorliegt. Die Ableitung erhält keine Version.
- Eine Version erscheint nur aus einer benannten Dateneigenschaft, strukturierten Herstellerkennung, einem eindeutig identifizierbaren Dateipfad, Header oder Bundle-Ausdruck. Next.js-Build-IDs, Hashes und generische Versionsfelder bleiben unberücksichtigt. Mehrere belegte Versionen bleiben als separate Werte und Quellen sichtbar. Server können Versionen zurückhalten oder absichtlich abweichende Werte veröffentlichen.
- Alt-Svc mit h3 bedeutet angekündigte Unterstützung. Scope bestätigt tatsächlich ausgehandeltes HTTP/3 erst aus URLSession-Metriken oder dem Navigation-Timing des WebKit-Hauptdokuments. Der Transport einer CDN-Ressource reicht dafür nicht aus. [Apple zu networkProtocolName](https://developer.apple.com/documentation/foundation/urlsessiontasktransactionmetrics/networkprotocolname)
- Die gemeinsame URLSession-Stichprobe umfasst maximal 64 Abrufaufträge pro Analyse bei höchstens fünf gleichzeitigen Downloads. Die separate WebKit-Navigation bleibt auf die Startseite begrenzt. Bei einem Fehler oder Timeout liefert Scope die statischen Ergebnisse weiter.

## Lizenzen und Pflege

Die Datenbank enthält gekennzeichnete **Apache-2.0-Erkennungssignaturen aus RetireJS** für JavaScript und Versionen sowie eigene Regeln für Web-, DNS- und Laufzeitsignale. Die Auswahl beschränkt sich auf Bibliothekserkennung. Die ausgelieferten Lucide-Symbole stehen unter ISC und MIT. Lizenztexte und Attributionen liegen in Resources/Notices. Die untersuchten Wappalyzer-Ableger von HTTP Archive und Enthec stehen unter GPLv3. Der MIT-Port Wappalyzergo verweist für seine Daten auf diese Ableger. Scope verwendet den unabhängigen Apache-2.0-Datenausschnitt. [RetireJS-Lizenz](https://github.com/RetireJS/retire.js/blob/master/LICENSE.md), [HTTP Archive](https://github.com/HTTPArchive/wappalyzer/blob/main/LICENSE), [Enthec WebAppAnalyzer](https://github.com/enthec/webappanalyzer/blob/main/CONTRIBUTING.md), [Lucide](https://lucide.dev/license)

Für neue Einträge in Resources/fingerprints.json sind ein eindeutiger Name, Kategorien, die offizielle Website und konkrete Signale vorgesehen. Eine versionGroup muss auf eine zur Technologie gehörige Regex-Gruppe zeigen. Für Laufzeitbelege akzeptiert global ausschließlich vorab zugelassene Objektpfade. minimumScore und minimumFamilies steuern die Meldeschwelle, requires benennt Voraussetzungen und implies dokumentiert gerichtete Ableitungen.

## Regressionen

| Technologie | Erkennbarer Beleg |
| --- | --- |
| Next.js und React | Next.js-Bootstrap mit expliziter Version, React-spezifische Bundle-Exporte und öffentliche Versions-Globals. |
| Lucide und Open Graph | Lucide-SVG-Klassen und benannte Open-Graph-Meta-Tags. |
| Cloudflare und HTTP/3 | Cloudflare-Belege aus HTTP oder DNS. HTTP/3 aus Alt-Svc und separat aus der beobachteten Navigation. |
| Turbopack und webpack | Bundlerspezifische Chunkregistrierung oder Laufzeitmarker. Ein im Next.js-Code erwähntes Build-Tool genügt nicht. |
| Framer Motion und Tailwind CSS | Motion-Laufzeitmarker sowie Tailwind-Lizenzbanner, Stylesheet-Layer oder CSS-Variablen. |
| Umami und Priority Hints | Umami-Skriptmerkmale und öffentliche Globals. Deklarierte fetchpriority-Attribute. |
| Fredoka, Geist, Geist Mono | Schriftfamilien in verlinkten oder eingebetteten Stylesheets. |

Der Offline-Selbsttest prüft unter anderem die WordPress-/WooCommerce-, Shopify- und Vue-Signalstichproben. Weitere Tests decken Versionsbelege, Versionskonflikte, Ableitungen, Mehrfachkategorien, Laufzeitsnapshots, DNS-Korroboration und HTTP/3 ab.

```sh
.build/verify/Build/Products/Debug/ScopeVerify --fellakte-build /Pfad/zum/fellakte-landing-build/.next
.build/verify/Build/Products/Debug/ScopeVerify --technologies --webkit \
  https://fellakte.de https://wordpress.org https://www.shopify.com https://vuejs.org
```

Der lokale FellAkte-Regressionslauf wertet tatsächlich erzeugte HTML-, JS- und CSS-Dateien aus. Netzwerk-Header, ausgehandelter Transport und consentabhängige Technologien können nur in einer Live-Navigation bestätigt werden. Der untersuchte FellAkte-Build registriert seine Chunks über webpack. Ein separat gespeichertes Dev-Bundle enthält die Turbopack-Registrierung.

Beim überprüften FellAkte-Stand wurden Next.js 16.4.6, React 19.3.0-canary-278794d7-20261002 und Tailwind CSS 4.2.1 mit konkreten Ressourcen belegt. Dazu kamen webpack, Lucide, Framer Motion, Open Graph, Priority Hints sowie Fredoka, Geist und Geist Mono. Die Live-Aufrufe von fellakte.de, wordpress.org, shopify.com und vuejs.org scheiterten im Build-Workspace an der DNS-Auflösung. Die Inhaltsregeln konnten in WebKit kompiliert werden. Der vollständige native WebKit-Laufzeitabruf bleibt in dieser Umgebung unbestätigt.
