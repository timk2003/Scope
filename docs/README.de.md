# Scope

[English](../README.md)

Native macOS-App für Website- und Unternehmensrecherche. Scope läuft ab macOS 14 auf Apple Silicon und Intel. Das Favicon wird bei einer neuen Analyse, falls abrufbar, lokal verkleinert und im Profil gespeichert. Der erste Abruf benötigt eine Internetverbindung. Auswertung, Verlauf, gespeicherte Profile und Favoriten liegen lokal. Die klassische Analyse kommt ohne Konto und API-Key aus.

## Starten

Die DMG öffnen und **Scope.app** nach **Applications** ziehen. Die DMG unterstützt Apple Silicon und Intel. Lokale Builds und CI-Artefakte sind ad hoc signiert und können beim ersten Start durch Gatekeeper blockiert werden. Für öffentliche Downloads lässt sich die DMG mit Developer ID signieren und bei Apple notarisieren.

Scope folgt der macOS-App-Sprache. Deutsch oder Englisch lässt sich unter **Systemeinstellungen → Allgemein → Sprache & Region → Programme** für Scope auswählen. Beim nächsten Start verwendet Scope die gewählte Sprache für Oberfläche, Berichtsdarstellung, PDF-Labels und KI-Antworten. Originalquellen, Zitate und die Schlüssel des JSON-Exports behalten ihre ursprüngliche Form.

Zum Entwickeln `Scope.xcodeproj` mit Xcode 16 oder neuer öffnen und das Schema **Scope** starten. XcodeGen ist nur bei Änderungen am Projektaufbau nötig.

```sh
xcodebuild -project Scope.xcodeproj -scheme Scope -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build

xcodebuild -project Scope.xcodeproj -scheme ScopeVerify \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/verify build

.build/verify/Build/Products/Debug/ScopeVerify --self-test
.build/verify/Build/Products/Debug/ScopeVerify https://fellakte.de https://www.apple.com/de/ https://www.wikipedia.org/
```

Der lokale Release-Build ist ad hoc signiert. Für die Weitergabe außerhalb des Entwicklungsrechners kann Scope mit einer Developer-ID signiert und notarisiert werden.

## Datenquellen

| Bereich | Abruf und Auswertung |
| --- | --- |
| Technologien | 561 lokal mitgelieferte Technologieprofile mit statischen und optionalen WebKit-Signalen. Signale aus HTTP-Headern, Cookie-Namen, Generator-Angaben, URLs, HTML und priorisiert ausgewählten CSS- und JavaScript-Dateien vom selben Ursprung. Details, Lizenzen und Regressionen stehen in [TECHNOLOGY.md](../TECHNOLOGY.md). Ein Versionswert erscheint bei einem vollständigen Versionssignal. |
| SEO | Startseite, robots.txt, Sitemap und bis zu zehn priorisierte interne URLs. Gesammelt werden Seitendaten, Weiterleitungen, Linkstatus in der Stichprobe und sprachgetrennte deutsche und englische Keywords aus redaktionellen Inhalten mit Apples Natural Language. Rechtsseiten zählen nicht zum Keyword-Korpus. |
| Unternehmen | Impressum, Datenschutz-, Kontakt- und Unternehmensseiten, JSON-LD, [GLEIF](https://www.gleif.org/en/lei-data/gleif-api) und zugeordnete offene Unternehmensdaten. Explizite Gründerangaben und namentliche Einträge auf Partnerseiten erhalten eigene Belege. Nationale Register verlinkt Scope für die manuelle Recherche. |
| Infrastruktur | [Google Public DNS](https://developers.google.com/speed/public-dns/docs/doh), [IANA RDAP-Bootstrap](https://data.iana.org/rdap/dns.json) und das zuständige Register, [RIPEstat](https://data.stat.ripe.net/), [crt.sh](https://crt.sh/) sowie TLS-Daten aus der beobachteten URLSession-Verbindung. |
| Digital Footprint | Verweise auf Profile, Stores, Bewertungsseiten, Presseportale und Stellenangebote in HTML oder JSON-LD. Instagram-, Facebook- und Store-Varianten werden über Profil- oder App-IDs zusammengeführt, soweit die URL diese erkennen lässt. Ergänzt durch verknüpfte Wikidata-Profile, [Apple iTunes Search](https://performance-partners.apple.com/search-api) und [Wayback Availability](https://doc-tools.readthedocs.io/en/ia-test-gsod/wayback_machine.html). |
| Security | Beobachtete HTTPS-Verbindung, Zertifikatsdetails, Header, Cookie-Attribute und öffentlich sichtbare E-Mail-DNS-Konfiguration. |
| Deep Research | Thematisch ausgewählte Belegstellen der Website, [Wikidata](https://www.wikidata.org/wiki/Wikidata:Data_access), verknüpfte Wikipedia-Einleitungen, kurze belegte Auszüge frei abrufbarer Verlagsartikel und Suchtreffer der [GDELT Pressesuche](https://blog.gdeltproject.org/gdelt-doc-2-0-api-debuts/). |

## Grenzen der Stichprobe

- Der statische Abruf wertet HTML und öffentliche Metadaten aus. Die optionale WebKit-Analyse führt die Skripte der Startseite isoliert aus. Cookie-Werte werden nicht im Bericht gespeichert. Antwortzeit und Größe gelten für den beobachteten HTTP-Abruf.
- Externe Links bleiben Quellenverweise. Die Statusprüfung beschränkt sich auf die interne Stichprobe. Scope liefert keine Suchmaschinenrankings, Suchvolumina, Traffic- oder Backlink-Zahlen.
- Scope honoriert robots.txt für weitere Abrufe. Pro Analyse gelten höchstens 64 Abrufaufträge, fünf gleichzeitige Downloads, Antwortgrößen- und Zeitlimits sowie ein Abbruch. Weiterleitungen sind separat auf fünf pro Abruf begrenzt.
- Namensgleiche Pressetreffer sind Recherchehinweise. Bis zu drei Artikel aus der Presse-Seite und der Pressesuche werden am Original geprüft, vorbehaltlich der Quellenzugriffsregeln. Wikidata wird einem Profil zugeordnet, wenn die angegebene offizielle Website übereinstimmt. LEI-Registerdaten decken Rechtsträger mit LEI ab. Externe Dienste können Daten redigieren, drosseln oder ganz verweigern.
- DKIM wird anhand publizierter domänenspezifischer Selektoren geprüft. CT-Namen sind historische Zertifikatsbeobachtungen. Ein ermittelter Netzbetreiber kann einen CDN-Endpunkt betreiben. Die Security-Ansicht bewertet beobachtete Antworten, ohne aktive Scans auszuführen.
- OpenRouter ist optional. Der API-Key liegt in der macOS-Keychain. Bei einer ausdrücklich gestarteten KI-Auswertung werden ausgewählte öffentliche Befunde und gegebenenfalls die eingegebene Frage an das gewählte Modell übertragen. KI-Antworten erscheinen separat vom exportierbaren Befundbericht und verweisen auf die übergebenen Belege. Die Modellauswahl toleriert zusätzliche Preisfelder und berücksichtigt Preis-Overrides. Kostenpflichtige Modelle erfordern eine Aktivierung in den Einstellungen.

## Verifikation

`ScopeVerify --self-test` spielt kontrollierte Antworten für alle sieben Module über dieselbe HTTP- und Analyse-Engine ab. Der Test umfasst auch lokale Speicherung und erneutes Öffnen, JSON- und mehrseitigen PDF-Export sowie Größen- und Request-Limits. Die Testdaten befinden sich nur im separaten Verifier-Target.

Scope berücksichtigt die macOS-Einstellung „Bewegung reduzieren“ für Hover, Analysebutton und Fortschrittsanzeige. Die Anzeige zählt abgeschlossene Analysemodule.

Der ARM64-Selbsttest und der lokale FellAkte-Regressionslauf sind in [TECHNOLOGY.md](../TECHNOLOGY.md) dokumentiert. Interaktive GUI-Tests und vollständige Live-Analysen sind in der Build-Umgebung eingeschränkt.
