# Abgleich: lokales Tierheim-Framework und SWDist 0.2.0 (14.12.2026)

Auf dem Rechner liegt unter `C:\Users\matth\OneDrive\00_Software\Packages` ein zweites, älteres Framework mit demselben Ziel: das Git-Repo `matthiasbonn/psadt-deployment-framework` (letzter Commit 23.07.2026) mit dem Tierheim-Framework (`12-Tierheim\Framework`) und rund 70 Paketdefinitionen in 14 Bereichen (`00-Baseline` bis `13-Governance`). Gesichtet wurde nur lesend, verändert wurde dort nichts.

## Vergleich

| Thema | Tierheim-Framework (lokal) | SWDist 0.2.0 (Projekt) |
| --- | --- | --- |
| Reifegrad | in Gebrauch gedacht, Doku, Wiki, Blogartikel, AdminWeb | PoC, noch nie auf Windows gelaufen |
| Paketbestand | **~70 Pakete**, Installer bewusst nicht in Git | 1 Beispiel (7-Zip) |
| PSADT | zentraler Bootstrap-Scaffold (Toolkit nicht je Paket kopiert), 4.1.7 | vollständiges PSADT-Paket als ZIP, 4.1.8 |
| Integrität | Hash-Manifest über alle Paketdateien | SHA-256 über `package.zip` |
| Ringe | feste Version je Ring (`dev`/`pilot`/`broad`), manuell hochschieben | Zeitstaffel ab `publishedAt` (Ring 0–3), Notbremse, Overrides |
| Zuweisung | Deployment Groups + Features, lokale `client.json`, zentrale Overrides je Client | Kategorien mit Regeln (Hostname, Chassis, OS, Tag, Register), Intents mit Konfliktregeln |
| Benutzerinteraktion | immer `-DeployMode Silent`, kein Verschieben, keine Deadline | PSADT-Dialoge, Verschieben, Deadline (`SWDIST_NODEFER`) |
| **Self-Service** | **fehlt** | WPF-Katalog mit abgesicherter Queue |
| Share-Zugriff ohne AD | keine Anmeldung im Agenten: setzt Zugriff des Computerkontos voraus (praktisch Domäne oder offener Share) | eigene Share-Konten, DPAPI-gespeichert, Inbox nur Schreiben |
| Statusrückmeldung | Clients schreiben nach `Framework\State` (Schreibrecht im Framework-Ordner) | getrennte `Inbox\` ohne Leserecht |
| Preflight | Speicher, Akku, Leerlauf, Pending Reboot | Speicher, OS-Build, Architektur |
| Reboot | Managed Reboot im Wartungsfenster | nur Status `pendingReboot`, Neustart fragt PSADT |
| Pins, Blocklisten, Rollback | ja (Client-Pin, Katalog-Block, `rollbackVersion`) | über Zuweisungen und Revisionen, kein Pin je Client |
| Reporting | Text- und HTML-Report, AdminWeb (Caddy) | Admin-Cmdlets, kein HTML |
| Code | ein Agent-Skript mit 1.221 Zeilen, keine automatisierten Tests | Module, reine Logik getrennt, 68 Pester-Tests |

## Bewertung

Beide lösen dasselbe Problem, und keins ist allein vollständig. Das Tierheim-Framework hat den **Paketbestand und die Betriebswerkzeuge**, SWDist hat die **Architektur für die ursprünglichen Ziele**: Self-Service, gestaffelte Ringe mit Deadline, Betrieb ohne AD und eine testbare Logik. Zwei Frameworks parallel zu pflegen, kostet doppelt und verwässert beide.

**Entschieden (Matthias, 14.12.2026):** SWDist ist der Kern. Umgesetzt in 0.3.0, Anleitung: [06-Migration-Tierheim.md](06-Migration-Tierheim.md). Übernommen wird:

1. ✓ **Paketbestand** per Konverter (`package.json.txt` + `detection.ps1` → `package.json` mit Detection-Typ `Script`).
2. ✓ **Zentraler Bootstrap-Scaffold** statt PSADT je Paket: spart Platz und macht PSADT-Updates zu einer Stelle.
3. Hash-Manifest über alle Dateien: nicht nötig, SWDist prüft `package.zip` und den Bootstrap per SHA-256.
4. ✓ **Preflight** (Akku, Pending Reboot). Leerlauf nicht (misst als SYSTEM nur Sitzung 0), Managed Reboot offen.
5. ✓ **Client-Pins und Blocklisten**, ✓ **HTML-Report**, AdminWeb später.

## Auffälligkeiten im lokalen Ordner (nicht verändert)

- **465 Dateien im Repo gelten als geändert, aber nur durch Zeilenenden** (inhaltlich identisch). Ursache: keine `.gitattributes`, vermutlich OneDrive bzw. `core.autocrlf`. Abhilfe: `.gitattributes` wie in SWDist anlegen, dann `git add --renormalize .` und committen.
- Git-Repo im OneDrive-Ordner: Sync kann `.git` beschädigen und erzeugt diese Zeilenenden-Unruhe. Besser außerhalb von OneDrive klonen, GitHub ist das Backup.
- Streukopie `00-Baseline\00-Onboarding\1.0.0\Invoke-AppDeployToolkit - Kopie.ps1`.
- PSADT im Scaffold ist 4.1.7, aktuell ist 4.1.8.
- **Alter Prototyp im Hauptordner** (Nov. 2025): `config\` (groups.json, packages.common.json, rollout.json), `Target\`, `flags\.trigger`, leere `scripts\` und `Install\`. `rollout.json` hat einen JSON-Fehler (`"Server]` ohne schließendes Anführungszeichen). Vorschlag: nach `_Archiv\Prototyp-2025-11\` verschieben.
- `00_Software` mischt Paket-Repo, Installer (Caddy, Cryptomator, Kopia) und Admin-Tools. Vorschlag: `Packages\` (Repo), `Installer\`, `Tools\`, `_Archiv\`.
