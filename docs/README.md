# Doku-Übersicht

**Einstieg ohne PSADT-Vorwissen:** das [Handbuch](handbuch/README.md) für ehrenamtliche IT-Betreuung (Grundbegriffe, Ersteinrichtung, Alltagsaufgaben, Fehlerhilfe, Betriebsblatt, Anleitung für Mitarbeitende). Die Dateien unten sind die technische Dokumentation.

| Datei | Wofür |
| --- | --- |
| [handbuch/](handbuch/README.md) | Handbuch für Einsteiger und Ehrenamtliche: verständlich, Schritt für Schritt, mit Rezepten und Vorlagen |
| [01-Architekturkonzept.md](01-Architekturkonzept.md) | Zielbild, Share-Struktur, Paketformat, Agent, Ringe/Kategorien, Self-Service, Sicherheit, Roadmap. Schnappschuss; das lebende Dokument ist das [Claude Doc](https://claude.ai/artifact/97ux5nnTaqQNpdjK1Aqedc) |
| [02-Entscheidungen.md](02-Entscheidungen.md) | getroffene und offene Entscheidungen, Abweichungen des PoC vom Konzept, Risiken |
| [03-PoC-Testplan.md](03-PoC-Testplan.md) | Testfälle für echte Windows-Hardware, mit Erwartung und Abbruchkriterium |
| [04-Review-2026-12-14.md](04-Review-2026-12-14.md) | Bewertung des PoC 0.1.0: was gut ist, was behoben wurde, was offen ist |
| [05-Abgleich-Tierheim-Framework.md](05-Abgleich-Tierheim-Framework.md) | Vergleich mit dem lokalen Tierheim-Framework, Empfehlung zur Zusammenführung |
| [06-Migration-Tierheim.md](06-Migration-Tierheim.md) | Schritt für Schritt: Tierheim-Pakete, Katalog und Clients nach SWDist übernehmen |
| [07-Signierung.md](07-Signierung.md) | Signierung von Config und Paketen: Einrichtung, Modi Off/Audit/Enforce, Zertifikatswechsel, Grenzen |
| [08-VM-Testanleitung.md](08-VM-Testanleitung.md) | Tests in einer Windows-VM: Pester unter PS 5.1/7, Ende-zu-Ende mit echtem PSADT, Test gegen echten Share, CI |
| [../CHANGELOG.md](../CHANGELOG.md) | Änderungen je Version |
| [../examples/packages/README.md](../examples/packages/README.md) | Paket bauen und veröffentlichen am Beispiel 7-Zip |

Leseweg für Ehrenamtliche und Einsteiger: [Handbuch](handbuch/README.md) → Grundbegriffe → Ersteinrichtung.

Leseweg für Technik-Interessierte: README im Hauptordner (Schnellstart) → Konzept, Abschnitt "Architekturüberblick" → VM-Testanleitung → Testplan.
