# Projektdokumentation — Active Directory Domänencontroller

| | |
|---|---|
| **Projekt** | Bereitstellung eines Domänencontrollers auf Windows Server 2022 Core |
| **Autor** | Abdelkarim Bourchkak |
| **Ausbildungsberuf** | Fachinformatiker für Systemintegration |
| **Umgebung** | Oracle VirtualBox |
| **Datum** | November 2026 |

---

## 1. Einleitung

Ohne zentrale Verzeichnisverwaltung liegen Benutzerkonten und Berechtigungen
auf jedem Arbeitsplatzrechner. Jede Änderung muss einzeln nachgezogen werden,
Rechte lassen sich nicht zentral prüfen, und ein ausgeschiedener Mitarbeiter
bleibt im Zweifel auf einzelnen Systemen aktiv.

Ziel dieses Projekts ist der Aufbau eines Active-Directory-Domänencontrollers
als Grundlage für zentrale Authentifizierung und Richtlinienverwaltung.

## 2. Ist-Zustand

- Rechner mit lokalen Benutzerkonten, keine zentrale Anmeldung
- Berechtigungen pro Arbeitsplatz unterschiedlich gepflegt
- Keine einheitlichen Kennwortrichtlinien
- Keine zentrale Protokollierung von Anmeldungen
- Softwareverteilung und Laufwerkszuordnung manuell

**Risiken:** widersprüchliche Rechte, kein zentraler Überblick, hoher
Verwaltungsaufwand, erschwerte Nachvollziehbarkeit bei Sicherheitsvorfällen.

## 3. Soll-Zustand

| Nr. | Anforderung | Umsetzung |
|---|---|---|
| A1 | Windows Server 2022 Core als virtueller Server | VirtualBox, 2 GB RAM, 40 GB |
| A2 | Statische IP und DNS | `192.168.1.18/24`, DNS `127.0.0.1` |
| A3 | Rolle AD-Domain-Services installieren | `Install-WindowsFeature` |
| A4 | Neue Gesamtstruktur erzeugen | `Install-ADDSForest`, `corp.local`, NetBIOS `CORP` |
| A5 | Server `DC01` in Betrieb nehmen | `Rename-Computer`, Neustart, `SConfig` |
| A6 | Wiederholbare Umsetzung | PowerShell-Skript mit Ist-Zustandsprüfung |

## 4. Projektumfang und Abgrenzung

**Enthalten:** virtuelle Maschine, Server-Core-Installation, Netzwerk,
Rolleninstallation, Heraufstufung, Statusprüfung, Bereitstellungs- und
Prüfskript sowie real ausgeführte OU-, GPO- und Backup-Skripte.

**Nicht enthalten:** zweiter Domänencontroller, DHCP, Dateidienste,
Zertifikatsdienste, Monitoring. Ein Wiederherstellungstest der
Systemstatussicherung und ein `gpresult`-Nachweis für die GPO-Wirkung auf ein
konkretes Benutzerkonto wurden nicht durchgeführt.

## 5. Netzplan

| Parameter | Wert |
|---|---|
| Computername | `DC01` |
| DNS-Domäne | `corp.local` |
| NetBIOS-Name | `CORP` |
| IPv4 | `192.168.1.18/24` |
| Gateway | `192.168.1.1` |
| DNS-Server | `127.0.0.1` |
| Funktionsebene | `Win2016` |

> **Zur Funktionsebene:** Windows Server 2022 kennt keine Ebene „2022“; die
> höchste verfügbare Wald- und Domänenebene ist Windows Server 2016. Erst
> Windows Server 2025 ergänzt `Win2025`. `Get-ADDomain` bestätigt
> `DomainMode = Windows2016Domain`.

## 6. Zeitplanung

| Phase | Tätigkeit | Geplante Zeit |
|---|---|---|
| 1 | VM erstellen, Server 2022 Core installieren | 45 min |
| 2 | Erstkonfiguration über `SConfig` | 15 min |
| 3 | Computername und Netzwerk setzen | 15 min |
| 4 | Rolle AD DS installieren | 15 min |
| 5 | Gesamtstruktur erzeugen, Neustart abwarten | 30 min |
| 6 | Verifikation und Fehlersuche | 30 min |
| 7 | Dokumentation | 60 min |
| | **Gesamt** | **ca. 3,5 h** |

## 7. Umsetzung

1. Virtuelle Maschine mit 2 GB RAM und 40 GB Festplatte erstellt,
   Windows Server 2022 Core installiert.
2. Administratorkennwort gesetzt, Anmeldung über `SConfig`.
3. Computername auf `DC01` gesetzt, Neustart durchgeführt.
4. Statische IPv4-Adresse mit Gateway gesetzt, DNS auf `127.0.0.1`.
5. Rolle `AD-Domain-Services` inklusive Verwaltungswerkzeugen installiert.
6. `Install-ADDSForest` mit `corp.local`, NetBIOS `CORP`, Funktionsebene
   `Win2016`, DNS integriert, Delegation deaktiviert ausgeführt.
7. Neustart abgewartet, Anmeldung als `CORP\Administrator`.
8. Status über `SConfig` geprüft.

Skripte:

- `../scripts/Deploy-DomainController.ps1` (ausgeführt)
- `../scripts/Test-DomainController.ps1` (ausgeführt, `C:\Logs\dc-test3.txt`)
- `../scripts/New-OrganisationStructure.ps1` (ausgeführt, `C:\Logs\ou3.log`)
- `../scripts/New-SecurityPolicies.ps1` (ausgeführt, `C:\Logs\gpo3.log`, `C:\Logs\gpo5.log`)
- `../scripts/Backup-SystemState.ps1` (ausgeführt, Ziel `E:\Backup`)

Die drei Erweiterungsskripte sind idempotent. Beim realen Lauf traten vier
Fehler auf, die behoben und erneut geprüft wurden: `Get-ADOrganizationalUnit`
mit `-Identity` statt `-Filter`, `Get-ADObject` statt
`Get-ADFineGrainedPasswordPolicy`, `dcdiag /test:` mit ungültigem Testnamen
sowie `wbadmin -backupTarget` mit einem Ordner statt dem Volume-Root `E:`.
Die FGPP wurde nach zwei weiteren Korrekturen (`-Filter` beim Lesen,
`msDS-PSOAppliesTo` per `Set-ADFineGrainedPasswordPolicy`) erfolgreich angelegt.
Ein Restore-Test steht aus. Der GPO-Wirkungsnachweis wurde als `gpresult /scope user /v`-Textreport erbracht (`docs/evidence/gpresult-testgp.txt`); der HTML-Parameter `/h` war im ausgeführten Aufruf fehlerhaft.

## 8. Testprotokoll

| # | Testfall | Erwartetes Ergebnis | Ergebnis | Status |
|---|---|---|---|---|
| T1 | Rolleninstallation | erfolgreich | ohne Fehler | bestanden |
| T2 | Heraufstufung | Validierung erfolgreich, Gesamtstruktur erstellt | Warnung zur DNS-Delegation (erwartet) | bestanden |
| T3 | Computername | `DC01` | `SConfig` und `$env:COMPUTERNAME` bestätigen `DC01` | bestanden |
| T4 | Domäne | `corp.local` | `Get-ADDomain`: `DNSRoot = corp.local`, `NetBIOSName = CORP` | bestanden |
| T5 | Dienste | NTDS, DNS, Netlogon, KDC aktiv | alle vier `Running` | bestanden |
| T6 | DNS-Server des DC | eigene Adresse | `DNS-Srv = 127.0.0.1` | bestanden |
| T7 | DNS-Auflösung | A-Record für `corp.local` | `nslookup` liefert `192.168.1.18` | bestanden |
| T8 | Freigaben | SYSVOL und NETLOGON vorhanden | `Get-SmbShare` listet beide | bestanden |
| T9 | Anmeldung | `CORP\Administrator` erfolgreich | `whoami` liefert `corp\administrator` | bestanden |
| T10 | `dcdiag`-Kerntests | keine Fehler | Connectivity, Advertising, Services, DnsBasic `BESTANDEN` | bestanden |
| T11 | `dcdiag` SystemLog | keine Fehler | EventID 6008/41 nach hartem Ausschalten der VM | erklärt, nicht behoben |
| T12 | OU-Struktur | OU-Baum und vier Gruppen vorhanden | `ou3.log`: 8 OUs und 4 Sicherheitsgruppen `vorhanden` | bestanden |
| T13 | GPOs und Verknüpfungen | drei GPOs, drei Verknüpfungen | `gpo3.log`: alle GPOs und Links `vorhanden`/`verknüpft` | bestanden |
| T14 | FGPP | `FGPP-IT-Admin` angelegt | `gpo5.log`: `angelegt: FGPP-IT-Admin` | bestanden |
| T15 | Systemstatussicherung | Sicherung auf `E:\Backup` | Exit-Code 0, Version `12/17/2026-00:05`, `Can recover: ... System State` | bestanden, Restore offen |

**Bewertung:** Bereitstellung, Betrieb, AD-Gesundheit und die Erweiterungen
sind belegt. Die einzige Abweichung ist der `SystemLog`-Test: Er bewertet
Ereignisse im Systemprotokoll, und dort stehen die EventIDs 6008 und 41 aus
dem Laborbetrieb (die VM wurde über VirtualBox hart aus- und eingeschaltet).
Active Directory ist davon nicht betroffen; die vier Kerntests bestehen.

### 8.1 Real ausgeführte Erweiterungen

Nachweise auf der Labor-VM `DC01`:

- `C:\Logs\ou3.log`: OU-Baum `Corp` mit `Benutzer`, `Computer`, `Gruppen`,
  `Servicekonten` und den Unter-OUs `IT`, `Vertrieb`, `Verwaltung`,
  `Clients`, `Server` sowie den Gruppen `GG-IT-Admin`, `GG-Vertrieb`,
  `GG-Verwaltung`, `GG-Client-Admins`.
- `C:\Logs\gpo3.log`: `GPO-Benutzer-Bildschirmsperre`,
  `GPO-Computer-SMB-Signatur`, `GPO-Computer-RDP-Zeitlimit` mit den
  jeweiligen OU-Verknüpfungen.
- `C:\Logs\gpo5.log`: `FGPP-IT-Admin` (16 Zeichen, 24 Verläufe, Sperre nach
  fünf Versuchen) angelegt und der Gruppe `GG-IT-Admin` zugewiesen.
- `C:\Logs\dc-test3.txt`: Domänenrolle 5, fünf Dienste `Running`, DNS- und
  Freigabeprüfung; `dcdiag /q` meldet nur den bekannten `SystemLog`-Fehler.
- `E:\Backup\systemstate-backup.log`: Sicherung mit
  `wbadmin start systemstatebackup -backupTarget:E:` erfolgreich
  (`Exit-Code 0`). `wbadmin get versions` meldet die Version
  `12/17/2026-00:05` auf `E:`, „Can recover: Volume(s), File(s),
  Application(s), System State“. Das Backup-Verzeichnis
  `E:\Backup\WindowsImageBackup\DC01` enthält die Kataloge und eine
  VHDX mit ~5,1 GB.

**Wiederhergestellt:** Nach einem erfolglosen WinRE/DSRM-Versuch wurde das
Administratorkennwort über einen offline getauschten `LogonUI.exe` im
`SYSTEM`-Kontext zurückgesetzt und die Anmeldung real geprüft. Danach wurde
`LogonUI.exe` aus der Basis-VDI wiederhergestellt und die temporäre
`reset.cmd` gelöscht. Das Kennwort steht nicht im Repository.

**Aufgeräumt:** Ein erfolgloser Versuch, einen temporären
`ResetAdmin`-Dienst zu registrieren, hatte einen Schlüssel unter
`ControlSet001\Services` hinterlassen. Der Schlüssel wurde offline aus der
`SYSTEM`-Struktur entfernt; eine erneute Prüfung meldet ihn nicht mehr.

**Offen:** Wiederherstellung der Sicherung (Restore). `gpresult`-Wirkungsnachweis liegt als Textreport vor (`docs/evidence/gpresult-testgp.txt`, 17.12.2026: `GPO-Benutzer-Bildschirmsperre` angewendet, `ScreenSaverIsSecure=1`, `ScreenSaveTimeOut=900`). HTML-`/h`-Report bleibt offen (Parameterfehler im Aufruf).

## 9. Fehlersuche

| Beobachtung | Prüfung | Lösung |
|---|---|---|
| Heraufstufung bricht in der Vorprüfung ab | DNS-Server des Servers | DNS auf `127.0.0.1` setzen |
| „Domain already exists“ | erreichbare Domäne im Netz | anderen Domänennamen wählen oder Netz trennen |
| Anmeldung mit UPN schlägt fehl | DNS-Suffix, SRV-Records | `Resolve-DnsName`, `dcdiag /test:dns` |
| Server reagiert nach Neustart nicht | RAM, Festplattenplatz | mindestens 2 GB RAM, ausreichend Platz |
| Zeitweite Fehler in `dcdiag` | Zeitsynchronisation | externen NTP konfigurieren |
| `dcdiag` meldet `SystemLog`-Fehler | EventID 6008/41 im Systemprotokoll | Ursache ist ein hartes Ausschalten der VM, kein AD-Fehler; sauber herunterfahren |
| OU-Suche meldet `ObjectNotFound` | `Get-ADOrganizationalUnit -Identity` mit DN | Suche auf `-Filter "DistinguishedName -eq '$dn'"` umstellen |
| FGPP-Anlage schlägt fehl | ADSI `Put` bzw. ungültiger Parameter `-AppliesTo` | `New-ADFineGrainedPasswordPolicy` und `Set-ADFineGrainedPasswordPolicy -Add @{ 'msDS-PSOAppliesTo' = ... }` verwenden |
| `wbadmin` Exit-Code -2 | Ziel war Ordner statt Volume-Root | `-backupTarget:E:` übergeben; `D:` ist bei eingehängter ISO das CD-ROM-Laufwerk |
| SYSVOL nicht erreichbar | DFS-Replikation initialisiert noch | einige Minuten warten, Ereignisprotokoll prüfen |

**Lehre aus der Umsetzung:** Die Warnung zur DNS-Delegation wirkt wie ein
Fehler, ist aber bei einer neuen Gesamtstruktur ohne Elternzone korrekt. Wer
sie als Fehler behandelt, sucht an der falschen Stelle.

## 10. Wirtschaftlichkeit

| Position | Bewertung |
|---|---|
| Hardware | keine zusätzliche Hardware, Virtualisierung vorhanden |
| Lizenz | Windows Server 2022 Evaluation für Laborzwecke |
| Nutzen | zentrale Anmeldung, einheitliche Rechte, weniger Verwaltungsaufwand |
| Aufwand | ca. 3,5 h Erstaufbau, geringer laufender Aufwand |
| Risiko | ein DC bedeutet Ausfall der Anmeldung bei Serverausfall |

## 11. Sicherheitsbewertung

**Umgesetzt:** Server Core ohne GUI, DSRM-Passwort interaktiv statt im
Skript, keine Klartextkennwörter im Repository, wiederholbare Bereitstellung.

**Schwachstellen:**

| Schwachstelle | Auswirkung | Gegenmaßnahme |
|---|---|---|
| Nur ein Domänencontroller | Totalausfall der Domänenanmeldung | zweiter DC mit DNS |
| Domäne `corp.local` | Kollision mit mDNS möglich | Subdomäne einer eigenen Domain |
| HTML-Report für GPO-Wirkung fehlt | Text-RSoP liegt vor, aber `gpresult /h` lieferte Parameterfehler | HTML-Export sauber wiederholen |
| Kein LAPS | lokale Administratorkennwörter statisch | LAPS einführen |
| Restore nicht getestet | Sicherung vorhanden, Wiederherstellung ungeübt | DSRM-Restore der Systemstatus-Sicherung üben |
| Kein Monitoring | Ausfall unbemerkt | Überwachung von NTDS, DNS, Netlogon |

## 12. Fazit und Reflexion

Die Gesamtstruktur `corp.local` ist aufgebaut, der Server `DC01` arbeitet als
Domänencontroller und DNS-Server. OU-Struktur, Gruppenrichtlinien, FGPP und
Systemstatussicherung wurden real ausgeführt und protokolliert.

**Fachlich gelernt:**

- Active Directory setzt funktionierendes DNS voraus.
- Die Reihenfolge Name → Netzwerk → Rolle → Heraufstufung ist bindend.
- Warnungen müssen fachlich eingeordnet werden, nicht nur weggeklickt.
- Server Core erzwingt saubere, skriptbasierte Administration.

**Methodisch gelernt:**

- Ein Bereitstellungsskript mit Ist-Zustandsprüfung ist zuverlässiger als
  eine Sammlung von Einzelbefehlen.
- Einrichtung und Nachweis sind zwei verschiedene Dinge.
- Grenzen zu dokumentieren erhöht die Glaubwürdigkeit der Arbeit.

**Verbesserungspotenzial:** zweiter DC, Restore-Test der Systemstatussicherung, sauberer HTML-Export für `gpresult /h` (Text-RSoP liegt vor), LAPS, Monitoring, externe Zeitsynchronisation.

## 13. Quellen

- Microsoft Learn: *Install-ADDSForest*
- Microsoft Learn: *Active Directory Domain Services*
- Microsoft Learn: *SConfig*
- Microsoft Learn: *dcdiag*
- Microsoft: *Best Practices for Active Directory Domain Names*
