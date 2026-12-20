<p align="center">
  <img src="assets/scope.webp" width="128" alt="Scope-Logo">
</p>

<h1 align="center">Scope</h1>

<p align="center">
  <strong>Eine URL. Das große Ganze.</strong>
</p>

<p align="center">
  Open-Source-Software für Website- und Unternehmensrecherche auf macOS.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-1f1f1f?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-1f1f1f?logo=swift&logoColor=FF3030" alt="Swift">
  <img src="https://img.shields.io/badge/License-MIT-1f1f1f" alt="MIT-Lizenz">
  <img src="https://img.shields.io/badge/Architecture-Local--first-1f1f1f" alt="Local-first">
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="../CONTRIBUTING.md">Mitwirken</a> ·
  <a href="../CHANGELOG.md">Changelog</a>
</p>

---

## Überblick

![Scope – Website- und Unternehmensrecherche](assets/showcase-image.png)

Native macOS-App für Website- und Unternehmensrecherche. Scope läuft ab macOS 14 auf Apple Silicon und Intel. Das Favicon wird bei einer neuen Analyse, falls abrufbar, lokal verkleinert und im Profil gespeichert. Der erste Abruf benötigt eine Internetverbindung. Auswertung, Verlauf, gespeicherte Profile und Favoriten liegen lokal. Die klassische Analyse kommt ohne Konto und API-Key aus.

- Native macOS-App
- Kostenlos und Open Source
- Local-first: Analysen bleiben auf deinem Mac
- Kein verpflichtendes Konto oder API-Key
- Nachvollziehbare Ergebnisse mit Quellen
- Optionale KI-Auswertung über OpenRouter

## Installation

Die Universal-DMG aus den [GitHub-Releases](https://github.com/timk2003/Scope/releases) öffnen und **Scope.app** nach **Programme** ziehen. Öffentliche DMGs werden mit Developer ID signiert und bei Apple notarisiert. CI-Builds sind ad hoc signierte Testartefakte. [Release-Anleitung](RELEASING.md)

Scope folgt der macOS-App-Sprache. Deutsch oder Englisch lässt sich unter **Systemeinstellungen → Allgemein → Sprache & Region → Programme** für Scope auswählen. Beim nächsten Start verwendet Scope die gewählte Sprache für Oberfläche, Berichtsdarstellung, PDF-Labels und KI-Antworten. Originalquellen, Zitate und die Schlüssel des JSON-Exports behalten ihre ursprüngliche Form.

## Was Scope erfasst

| Bereich | Befunde |
| --- | --- |
| Technologien | Frameworks, Analytics, Schriftarten und Hosting mit Signalstärke, Version und Erkennungsbeleg. Unter **Plattformdetails** findest du öffentlich eingebundene WordPress-Themes und Plugins, Shopify-Apps und Shop-Signale sowie Webflow-Sitedetails. Für weitere unterstützte Plattformen zeigt Scope die verfügbaren öffentlichen Signale. [Technologieerkennung](../TECHNOLOGY.md) |
| SEO & Keywords | Titel, Canonicals, Überschriften, strukturierte Daten, Bild-Alt-Texte, robots.txt, Sitemaps und Statuschecks für interne Links in der Stichprobe. Scope extrahiert deutsche und englische Keywords getrennt aus redaktionellen Inhalten. |
| Unternehmen | Firmendaten, berufliche Personenprofile und geschäftliche Kontakte. Dazu kommen öffentlich dokumentierte Produkte und Funktionen, Preise mit Währung und Abrechnungsintervall, Finanzbelege, Muttergesellschaften, Marken und Partner. |
| Infrastruktur | DNS, Hosting- und Netzwerkdaten, Domainregistrierung, Zertifikatstransparenz, TLS und öffentlich sichtbare E-Mail-Konfiguration. |
| Digitaler Fußabdruck | Öffentliche Profile, Apps, Bewertungsportale und Kanäle wie Newsletter und Partnerprogramme. Beobachtete CRM- und Tracking-Integrationen sind separat von den Kanalverweisen sichtbar. App-Store-Bewertungen erscheinen mit Land und Anzahl, soweit verfügbar. |
| Sicherheit | Passive Beobachtungen zu TLS, Security-Headern, Cookie-Attributen und öffentlich dokumentierten E-Mail-Einstellungen. |
| Vertiefte Recherche | Unternehmensquellen und öffentliche Daten aus unter anderem GLEIF, Wikidata, Wikipedia, GitHub und GDELT. Quellenbelegte Pressestellen und Suchhinweise bleiben unterscheidbar. Scope trennt ausdrücklich genannte Wettbewerber, Alternativen und unternehmenseigene Vergleiche. |

## Mit den Ergebnissen arbeiten

- Öffne einen Befund für Originalquelle, Abrufzeitpunkt und Vertrauenswürdigkeit. Kontaktkarten bieten je nach Eintrag Aktionen zum Kopieren, Mailen und Anrufen.
- Speichere Profile und Favoriten, öffne frühere Analysen im lokalen Verlauf oder exportiere einen Bericht als PDF oder JSON.
- Vergleiche zwei Unternehmen anhand ihrer Produkte, Preise, Marketingkanäle, Technologien und SEO-Daten. Für dieselbe Website zeigt der Zeitvergleich, welche Versionen, Preise, Personen, Beziehungen und Metadaten sich in den gespeicherten Stichproben unterscheiden.

[Quellen, Abdeckung und Verifikation](INTELLIGENCE.md)

## Grenzen der Stichprobe

- Der statische Abruf wertet HTML und öffentliche Metadaten aus. Die optionale WebKit-Analyse führt die Skripte der Startseite isoliert aus. Cookie-Werte werden nicht im Bericht gespeichert. Antwortzeit und Größe gelten für den beobachteten HTTP-Abruf.
- Externe Links bleiben Quellenverweise. Die Statusprüfung beschränkt sich auf die interne Stichprobe. Scope liefert keine Suchmaschinenrankings, Suchvolumina, Traffic- oder Backlink-Zahlen.
- Scope honoriert robots.txt für weitere Abrufe. Pro Analyse gelten höchstens 64 Abrufaufträge, fünf gleichzeitige Downloads, Antwortgrößen- und Zeitlimits sowie ein Abbruch. Weiterleitungen sind separat auf fünf pro Abruf begrenzt.
- Namensgleiche Pressetreffer sind Recherchehinweise. Bis zu drei Artikel aus der Presse-Seite und der Pressesuche werden am Original geprüft, vorbehaltlich der Quellenzugriffsregeln. Wikidata wird einem Profil zugeordnet, wenn die angegebene offizielle Website übereinstimmt. LEI-Registerdaten decken Rechtsträger mit LEI ab. Externe Dienste können Daten redigieren, drosseln oder ganz verweigern.
- DKIM wird anhand publizierter domänenspezifischer Selektoren geprüft. CT-Namen sind historische Zertifikatsbeobachtungen. Ein ermittelter Netzbetreiber kann einen CDN-Endpunkt betreiben. Die Security-Ansicht bewertet beobachtete Antworten, ohne aktive Scans auszuführen.

## Optionale KI-Auswertung

Hinterlege einen OpenRouter-Key unter **Einstellungen → OpenRouter**. Mit **API-Key prüfen** kannst du die Anmeldung testen. Der Key liegt in der macOS-Keychain. Kostenlose Modelle sind voreingestellt. Kostenpflichtige Modelle erfordern eine Aktivierung in den Einstellungen.

Scope kann Kurzfassungen, berufliche Porträts, Geschäftsmodell- und Wettbewerbsvergleiche oder Pressezusammenfassungen erstellen. Bei einer ausdrücklich gestarteten KI-Auswertung sendet Scope ausgewählte öffentliche Belege und deine Frage. Antworten und zitierte Quellen erscheinen separat vom Analysebericht.

## Entwickeln und testen

Öffne `Scope.xcodeproj` mit Xcode 27.2 und starte das Schema **Scope**. Das Projekt verwendet keine zusätzlichen Swift-Pakete. XcodeGen ist nur bei Änderungen am Projektaufbau nötig.

~~~sh
xcodebuild -project Scope.xcodeproj -scheme ScopeVerify \
  -derivedDataPath .build/verify build

.build/verify/Build/Products/Debug/ScopeVerify --self-test

./scripts/build_dmg.sh
~~~

Der Selbsttest prüft alle sieben Module, darunter Identitätszuordnung, Kontakte, WordPress-, Shopify- und Webflow-Signale, Preisänderungen, OpenRouter-Antworten, lokale Speicherung und Exporte.

Öffentliche Referenzseiten lassen sich auch über die Kommandozeile analysieren:

~~~sh
.build/verify/Build/Products/Debug/ScopeVerify --technologies --intelligence \
  https://fellakte.de https://wordpress.org/news/ https://www.allbirds.com/ https://webflow.com/
~~~

## Mitwirken

Beiträge zum Projekt, Feedback und neue Technologie-Fingerprints sind willkommen. Hinweise findest du in den [Contribution Guidelines](../CONTRIBUTING.md).

## Lizenz

Scope steht unter der [MIT-Lizenz](../LICENSE). Die importierten RetireJS-Fingerprints und Lucide-Symbole behalten ihre ursprünglichen Lizenzen. Siehe [Hinweise zu Drittanbietern](../Resources/Notices/Fingerprint-Attribution.txt).

---

**Scope** – Ein Open-Source-Projekt von [Tim Krisch](https://github.com/timk2003).
