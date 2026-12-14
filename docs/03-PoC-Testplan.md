# PoC-Testplan SWDist

Ziel: Nachweis, dass Pull-Verteilung, Ringe, Kategorien, Self-Service und Reporting auf echten Windows-Clients ohne AD funktionieren. Jeder Fall hat ein prüfbares Ergebnis. Abbruchkriterium für den PoC ist ein Fall der Gruppe A, der sich nicht lösen lässt.

## Labor

| Rolle | Vorschlag |
| --- | --- |
| Fileserver | Windows Server 2022/2025 in Workgroup, Share `\\FS01\SWDist$` |
| Admin-PC | Windows 11 mit PSAppDeployToolkit 4.1.8 (`Install-Module PSAppDeployToolkit -RequiredVersion 4.1.8`) |
| Client A | Windows 11, Workgroup, Ring 0, Kategorien Alle + Buchhaltung |
| Client B | Windows 11, Workgroup, Ring 2, Kategorien Alle + Marketing, möglichst ein echtes Notebook |
| Client C (optional) | Windows 11, Entra-joined, Agent per Install-Skript |

Testpakete: 7-Zip (MSI, Required), Notepad++ (EXE, Available), ein Paket mit absichtlich falscher Detection, ein Paket mit Exit-Code 60001.

## A: Grundfunktion (muss)

| # | Fall | Erwartung |
| --- | --- | --- |
| A1 | `Initialize-SWDistFileServer.ps1` | Share verschlüsselt, swdist-client kann Repository lesen, Inbox\status beschreiben, Inbox nicht auflisten, Admin\ nicht öffnen |
| A2 | `Install-SWDistAgent.ps1` auf Client A | Task `\SWDist\SWDist Agent` als SYSTEM, `share.cred` nur SYSTEM/Admins, Katalog-Verknüpfung im Startmenü |
| A3 | Erster Agent-Lauf | `Inbox\register\<ClientId>.json` und `Inbox\status\<ClientId>.json` vorhanden, Log ohne Fehler |
| A4 | `Approve-SWDistClient`, 7-Zip Required für Alle | Client A installiert im nächsten Lauf, Status `Installed`, Marker unter `HKLM:\SOFTWARE\SWDist\Packages\7zip` |
| A5 | Zweiter Lauf ohne Änderung | keine Aktion (idempotent), kein neuer Log-Upload in `Inbox\logs` |
| A6 | 7-Zip manuell deinstallieren | nächster Lauf installiert erneut (Detection, nicht Marker) |
| A7 | Share nicht erreichbar (Netz aus) | Lauf endet sauber, gecachte Config, keine Installation |

## B: Ringe und Kategorien

| # | Fall | Erwartung |
| --- | --- | --- |
| B1 | Neue 7-Zip-Version veröffentlichen und zuweisen | Client A (Ring 0) sofort, Client B (Ring 2) erst nach 7 Tagen; vorher zeigt `Get-SWDistTargetPreview` die Vorversion |
| B2 | `Set-SWDistAssignment -Package 7zip -Version <neu> -Category Alle -RingOverrides @{ 2 = (Get-Date) }` | Client B aktualisiert im nächsten Lauf |
| B3 | `Suspend-SWDistAssignment` | keine weiteren Installationen; installierte Clients bleiben |
| B4 | Kategorie Notebooks (Chassis `Laptop`; VMs melden `Virtual`) | nur echte Notebooks bekommen das Notebook-Paket |
| B5 | Excluded für Kiosk + Required für Alle | Kiosk-Client installiert nicht und sieht es nicht im Katalog |
| B6 | Uninstall-Zuweisung (`Add-SWDistAssignment -Intent Uninstall`) | Client A (Ring 0) entfernt sofort, Status `Removed`; Client B (Ring 2) erst nach 7 Tagen, vorher bleibt die Required-Zuweisung wirksam |
| B7 | Uninstall-Zuweisung mit `Suspend-SWDistAssignment`, danach `Set-SWDistAssignment -Immediate` | angehalten: nichts wird entfernt; Immediate: auch Ring 2 entfernt im nächsten Lauf |
| B8 | Ältere Version unter der Mindestversion installiert (z. B. 7-Zip 24.x), dann Uninstall-Zuweisung | wird trotzdem entfernt (`uninstallDetection` ist versionsfrei) |
| B9 | Deinstallation je eines MSI-, EXE- und Store-Pakets aus `packages/` (z. B. 7zip, notepadplusplus, windowsterminal) und eines Config-Pakets (`clientconfig-*`) | Software bzw. Marker weg, Status `Removed`, kein `DetectionMismatch` |

## C: PSADT-Verhalten

| # | Fall | Erwartung |
| --- | --- | --- |
| C1 | Required mit angemeldetem Benutzer, DeployMode Auto | PSADT-Dialog (Programme schließen/Verschieben) erscheint in der Benutzersitzung |
| C2 | Benutzer verschiebt | Exit 1602, Status `Deferred`, kein Fehlversuch |
| C3 | Deadline abgelaufen | kein Verschieben-Button (`SWDIST_NODEFER=1` wirkt) |
| C4 | Paket mit Exit 3010 | Status `pendingReboot: true`, nach Neustart wieder false |
| C5 | Paket mit Exit 60001 | Wiederholung nach 2 h, 8 h, 24 h, nach 5 Versuchen Stopp; neue Revision setzt zurück |
| C6 | Paket mit falscher Detection | `DetectionMismatch` im Status, keine Endlosschleife |
| C7 | Außerhalb des Wartungsfensters | Pflichtinstallation wartet, Self-Service läuft sofort |
| C8 | PSADT-Logs (Paket mit `New-SWDistPackage` angelegt, MSI-Paket) | PSADT- und MSI-Logs landen in `C:\ProgramData\SWDist\Logs\PSADT` und nach dem Lauf in `Inbox\logs` |
| C9 | Wartungsfenster über Mitternacht (`22:00`–`06:00`) | Pflichtinstallation startet nachts, nicht am Tag |

## D: Self-Service

| # | Fall | Erwartung |
| --- | --- | --- |
| D1 | Standardbenutzer öffnet Software-Katalog | sieht nur Available-Pakete seiner Kategorien, Pflichtpakete als "verwaltet" |
| D2 | Installieren klicken | Task startet ohne Adminrechte, PSADT interaktiv, Status wechselt auf Installiert |
| D3 | Deinstallieren eines selbst installierten Pakets | erlaubt; bei Pflichtsoftware Button deaktiviert |
| D4 | Manipulierter Auftrag (fremde ID, Pfad, `Execute`) per Hand in Queue | abgelehnt und protokolliert |
| D5 | Benutzer versucht `Queue\` aufzulisten oder fremde Aufträge zu lesen | Zugriff verweigert |
| D6 | 11 Aufträge in einer Stunde | elfter abgelehnt (RateLimit) |

## E: Sicherheit und Betrieb

| # | Fall | Erwartung |
| --- | --- | --- |
| E1 | Mit swdist-client in Repository schreiben | verweigert |
| E2 | package.zip auf dem Share austauschen | Client verweigert (SHA-256), Status Failed |
| E3 | `assignments.json` mit Syntaxfehler | Clients arbeiten mit letzter gültiger Config, Log-Eintrag |
| E4 | EDR/Defender aktiv | Agent läuft ohne Blockade (sonst Ausnahme für signierten Agent planen) |
| E5 | `Uninstall-SWDistAgent.ps1` | Task, Dateien und Anmeldedaten weg, Software bleibt |

## F: Übernahme Tierheim (0.3.0)

| # | Fall | Erwartung |
| --- | --- | --- |
| F1 | `Publish-SWDistBootstrap -Path .\bootstrap\psadt-4.1.8 -Id psadt-4.1.8` | `Repository\Bootstrap\psadt-4.1.8\bootstrap.zip` + `bootstrap.json` mit PSADT-Version 4.1.8 |
| F2 | `ConvertFrom-SWDistTierheimRepository -Area 12-Tierheim` | 9 Pakete im Staging, Warnungen nur bei echten Widersprüchen |
| F3 | GIMP veröffentlichen und für Client A zuweisen | Agent ergänzt Bootstrap im Cache, Installation still, `detect.ps1` meldet installiert |
| F4 | `bootstrap.zip` auf dem Share austauschen | Client verweigert (SHA-256), Status Failed |
| F5 | Paket mit `requireACPower` auf Notebook im Akkubetrieb | Status Pending, kein Fehlversuch; am Netz installiert |
| F6 | `Import-SWDistTierheimCatalog`, Client in Ring 3 | Ring 0–2 bekommen die Katalogversion, Ring 3 nichts |
| F7 | `Set-SWDistClient -Pin`/`-Block` | Pin installiert die gepinnte Version; Block: Paket wird nicht mehr installiert und verschwindet aus dem Katalog, vorhandene Installation bleibt |
| F8 | `New-SWDistStatusReport` | HTML zeigt alle Clients, Fehler rot, neue Clients als Hinweis |

## G: Signierung und Paketbestand (0.5.0)

Automatisch vorab: `.\tests\Invoke-SWDistTests.ps1 -E2E` in der VM ([Anleitung](08-VM-Testanleitung.md)).

| # | Fall | Erwartung |
| --- | --- | --- |
| G1 | `Enable-SWDistSigning`, Client mit `-TrustedThumbprint` (Enforce) | `Test-SWDistRepositorySignature` ohne Fehler, Agent-Log „Signaturprüfung: Enforce“, Installation wie in A4 |
| G2 | `assignments.json` auf dem Share von Hand ändern (ohne Admin-Modul) | Client arbeitet mit dem letzten gültigen Stand, Log „Signaturprüfung … fehlgeschlagen“ |
| G3 | Ältere `assignments.json` + `.sig` aus `Admin\History` zurückkopieren | Client lehnt ab („älter signiert“) |
| G4 | Fremdes Zertifikat signiert `package.json` neu | Paket wird nicht installiert, Status Failed |
| G5 | Client im Modus Audit, Fall G2 | Client verwendet die Änderung, Warnung im Log |
| G6 | Admin-PC ohne Zertifikat: `Add-SWDistAssignment` | bricht ab („Signierung ist auf diesem Share Pflicht“), nichts geschrieben |
| G7 | `New-SWDistPackageVersion -Path .\packages\notepadplusplus\1.0.0 -InstallerPath <npp-Installer>` | neuer Ordner mit der Version aus dem Installer, `Test-SWDistPackageReadiness` leer, Installation + Detection mit Mindestversion |
| G8 | `Publish-SWDistPackage .\packages\notepadplusplus\1.0.0` | verweigert („AppVersion 'Current'“) |
| G9 | Windows Terminal (MSIX) installieren und deinstallieren | Detection über `Get-AppxProvisionedPackage`, nach Deinstallation nicht mehr bereitgestellt |

## Messwerte für die Entscheidung nach dem PoC

Laufzeit eines Agent-Laufs ohne Aktion, Last auf dem Fileserver bei gleichzeitigem Start aller Clients, Anzahl manueller Eingriffe pro Paket, Erfolgsquote je Ring.
