# Windows Server 2022 Core als Active-Directory-Domänencontroller

[![CI](https://github.com/karim-bourchkak/Windows-Server-2022-Domain-Controller/actions/workflows/ci.yml/badge.svg)](https://github.com/karim-bourchkak/Windows-Server-2022-Domain-Controller/actions/workflows/ci.yml)

Bereitstellung eines **Windows Server 2022 (Server Core)** als erster
Domänencontroller einer neuen Active-Directory-Gesamtstruktur in VirtualBox:
Rolle installieren, Gesamtstruktur `corp.local` erzeugen, Inbetriebnahme
verifizieren.

| | |
|---|---|
| **Autor** | Abdelkarim Bourchkak |
| **Umgebung** | Oracle VirtualBox, Windows Server 2022 (Server Core) |
| **Themen** | Active Directory DS, DNS, Server Core, PowerShell, DSRM |
| **Bezug** | Fachinformatiker für Systemintegration |
| **CI** | GitHub Actions: PowerShell-Syntaxprüfung aller Skripte |

---

## Inhaltsverzeichnis

1. [Projektüberblick](#1-projektüberblick)
2. [Lernziele](#2-lernziele)
3. [Umgebung und Netzplan](#3-umgebung-und-netzplan)
4. [Technischer Hintergrund](#4-technischer-hintergrund)
5. [Umsetzung](#5-umsetzung)
6. [Verifikation und Testprotokoll](#6-verifikation-und-testprotokoll)
7. [Typische Fehler und Hinweise](#7-typische-fehler-und-hinweise)
8. [Sicherheitsbewertung und Grenzen](#8-sicherheitsbewertung-und-grenzen)
9. [Erweiterungsmöglichkeiten](#9-erweiterungsmöglichkeiten)
10. [Fazit und Reflexion](#10-fazit-und-reflexion)
11. [Dateien](#11-dateien)
12. [Quellen](#12-quellen)

---

## 1. Projektüberblick

Ein Unternehmen ohne zentrale Verzeichnisverwaltung pflegt Benutzerkonten,
Gruppen und Berechtigungen lokal auf jedem Rechner. Das ist nicht skalierbar,
nicht auditierbar und führt zu widersprüchlichen Rechten. Active Directory
löst dieses Problem durch eine zentrale, hierarchische Datenbank.

In diesem Projekt wird die **kleinste sinnvolle AD-Umgebung** aufgebaut: ein
einzelner Server, der gleichzeitig Domänencontroller und DNS-Server ist.

**Anforderungen:**

| Nr. | Anforderung |
|---|---|
| A1 | Windows Server 2022 Core als virtueller Server betreiben |
| A2 | Statische IP-Konfiguration und DNS vorbereiten |
| A3 | Rolle AD-Domain-Services installieren |
| A4 | Neue Gesamtstruktur `corp.local` mit NetBIOS-Namen `CORP` erzeugen |
| A5 | Server als `DC01` in Betrieb nehmen und Status verifizieren |
| A6 | Wiederholbare, dokumentierte Umsetzung per PowerShell |

**Warum Server Core?** Ohne grafische Oberfläche: kleinerer Patchbedarf,
weniger Angriffsfläche, geringerer Ressourcenverbrauch. Der Preis ist die
Bedienung ausschließlich über `SConfig` und PowerShell.

---

## 2. Lernziele

- Unterschied zwischen **Gesamtstruktur**, **Domäne**, **Organisationseinheit**
  und **Standort** erklären
- Die Rolle **AD DS** installieren und einen Server **heraufstufen**
- **DNS** als Voraussetzung für Active Directory verstehen und einrichten
- **SConfig** auf Server Core sicher bedienen
- Ein **wiederholbares Bereitstellungsskript** schreiben statt Einzelbefehle
  zu tippen
- Inbetriebnahme **nachweisen** (Dienste, DNS, `dcdiag`) statt zu vermuten

---

## 3. Umgebung und Netzplan

| Komponente | Wert |
|---|---|
| Hypervisor | Oracle VirtualBox |
| Betriebssystem | Windows Server 2022 Datacenter Evaluation (Server Core) |
| Computername | `DC01` |
| DNS-Domäne | `corp.local` |
| NetBIOS-Name | `CORP` |
| Funktionsebene | Windows Server 2016 (`Win2016`) |
| Arbeitsspeicher | 2 GB |
| Festplatte | 40 GB, dynamisch |

**Netzplan:**

| Parameter | Wert |
|---|---|
| IPv4-Adresse | `192.168.1.18/24` |
| Standardgateway | `192.168.1.1` |
| DNS-Server | `127.0.0.1` (der DC selbst) |
| Virtueller Adapter | `Ethernet`, VirtualBox-NAT |

> **Wichtig:** Der Domänencontroller muss auf sich selbst als DNS-Server
> zeigen. Zeigt er auf einen externen Resolver, findet er seine eigenen
> SRV-Records nicht und die Domänenanmeldung schlägt fehl.

> **Hinweis zur Laborumgebung:** Der Adapter läuft im VirtualBox-NAT-Modus,
> die Adresse wurde statisch gesetzt (`DHCP = Disabled`, per
> `Get-NetIPInterface` geprüft). Für einen Domänencontroller, der nur die
> eigene Domäne auflösen muss, genügt das. Für Windows-Updates oder externe
> Zeitsynchronisation wäre ein erreichbares Gateway nötig — das ist bewusst
> nicht Teil dieses Projekts.

---

## 4. Technischer Hintergrund

### Active Directory Domain Services (AD DS)

AD DS ist ein Verzeichnisdienst. Es speichert Objekte — Benutzer, Computer,
Gruppen, Drucker — in einer hierarchischen Datenbank (`NTDS.dit`) und stellt
sie über LDAP bereit. Authentifizierung erfolgt über **Kerberos**.

### Gesamtstruktur, Domäne, OU

```
Gesamtstruktur  corp.local
└── Domäne      corp.local
    ├── Organisationseinheiten (OU)   z. B. Benutzer, Computer, Gruppen
    └── Objekte                        Benutzer, Computer, GPOs
```

Die **Gesamtstruktur** ist die Sicherheitsgrenze: Alle Domänen einer
Gesamtstruktur teilen sich Schema und Konfigurationspartition.

### Warum DNS zwingend ist

Clients finden Dienste über **SRV-Records** im DNS, zum Beispiel
`_ldap._tcp.dc._msdcs.corp.local`. Ohne funktionierendes DNS gibt es keine
Domänenanmeldung — unabhängig davon, wie korrekt AD konfiguriert ist.

### Die Rolle des ersten DC

Der erste Domänencontroller einer Gesamtstruktur hält alle
**FSMO-Rollen** (Schema Master, Domain Naming Master, RID Master, PDC
Emulator, Infrastructure Master). In einer Umgebung mit nur einem DC liegen
alle fünf auf demselben Server — das ist zulässig, aber ein Single Point of
Failure.

### Funktionsebene: warum nicht „2022“?

Windows Server 2022 führt **keine neue Gesamtstruktur- oder Domänenebene**
ein. Die höchste verfügbare Ebene bleibt Windows Server 2016; `Win2022`
existiert als Wert nicht (erst Windows Server 2025 ergänzt `Win2025`).
Deshalb wird `Install-ADDSForest` mit `Win2016` aufgerufen — `Get-ADDomain`
bestätigt anschließend `DomainMode = Windows2016Domain`.

### DSRM

Der **Directory Services Restore Mode** ist ein separates
Wiederherstellungskonto mit eigenem Passwort. Es wird bei der Heraufstufung
gesetzt und ist die letzte Möglichkeit, eine beschädigte AD-Datenbank
offline zu reparieren. Das Passwort gehört in einen Passwortmanager — nicht
in ein Skript.

### SYSVOL und NETLOGON

`SYSVOL` wird über DFS-R zwischen Domänencontrollern repliziert und enthält
Gruppenrichtlinien sowie Skripte. `NETLOGON` ist die Freigabe für
Anmeldeskripte. Beide müssen nach der Heraufstufung erreichbar sein.

---

## 5. Umsetzung

### Überblick der Schritte

| Schritt | Aktion | Werkzeug |
|---|---|---|
| 1 | Virtuelle Maschine erstellen, Server 2022 Core installieren | VirtualBox |
| 2 | Administratorkennwort setzen, `SConfig` starten | SConfig |
| 3 | Computername auf `DC01` setzen, neu starten | PowerShell |
| 4 | Statische IP und DNS `127.0.0.1` setzen | `New-NetIPAddress` |
| 5 | Rolle AD-Domain-Services installieren | `Install-WindowsFeature` |
| 6 | Gesamtstruktur erzeugen | `Install-ADDSForest` |
| 7 | Neustart, Anmeldung als `CORP\Administrator` | — |
| 8 | Status prüfen | `SConfig`, `dcdiag` |

### Schritt 3 — Computername

```powershell
Rename-Computer -NewName 'DC01' -Force
Restart-Computer
```

### Schritt 4 — Netzwerk

```powershell
New-NetIPAddress -InterfaceAlias 'Ethernet' -IPAddress 192.168.1.18 `
    -PrefixLength 24 -DefaultGateway 192.168.1.1
Set-DnsClientServerAddress -InterfaceAlias 'Ethernet' -ServerAddresses 127.0.0.1
```

### Schritt 5 — Rolle installieren

```powershell
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
```

### Schritt 6 — Gesamtstruktur erzeugen

```powershell
Install-ADDSForest `
    -DomainName 'corp.local' `
    -DomainNetbiosName 'CORP' `
    -ForestMode 'Win2016' `
    -DomainMode 'Win2016' `
    -InstallDns:$true `
    -CreateDnsDelegation:$false `
    -DatabasePath 'C:\Windows\NTDS' `
    -LogPath 'C:\Windows\NTDS' `
    -SysvolPath 'C:\Windows\SYSVOL' `
    -NoRebootOnCompletion:$false `
    -Force:$true
```

Das DSRM-Passwort wird interaktiv abgefragt und **nicht** im Skript
gespeichert.

### Bereitstellungsskript

Statt die Befehle einzeln zu tippen, liegt der Ablauf als Skript bei:

- [`scripts/Deploy-DomainController.ps1`](scripts/Deploy-DomainController.ps1)

Das Skript ist **wiederholbar** aufgebaut: Es prüft vor jedem Schritt den
Ist-Zustand, benennt den Server um, setzt die Netzwerkkonfiguration,
installiert die Rolle und stuft herauf. Nach dem Umbenennen erkennt es den
ausstehenden Neustart und bricht mit einem klaren Hinweis ab — ein zweiter
Lauf setzt an der richtigen Stelle fort.

```powershell
# Standardwerte (DC01, corp.local, 192.168.1.18/24)
.\Deploy-DomainController.ps1

# abweichende Werte
.\Deploy-DomainController.ps1 -ComputerName DC02 -DomainName intern.example.com `
    -IpAddress 10.0.0.10 -PrefixLength 24 -DefaultGateway 10.0.0.1
```

### Prüfskript

- [`scripts/Test-DomainController.ps1`](scripts/Test-DomainController.ps1)

Das Skript ändert nichts. Es prüft Computername, Domänenrolle, Dienste
(`NTDS`, `DNS`, `Netlogon`, `KDC`, `W32Time`), Gesamtstruktur- und
Domänenmodus, DNS-Auflösung, SYSVOL-/NETLOGON-Freigaben und die
`dcdiag`-Haupttests — und schreibt einen Bericht nach `C:\Logs`.

### Real ausgeführte Erweiterungen: OUs, GPOs und Backup

Die drei Erweiterungsskripte wurden auf dem Domänencontroller `DC01`
ausgeführt. Die Nachweise liegen als Logs auf der VM und sind in
[`docs/Projektdokumentation.md`](docs/Projektdokumentation.md#81-real-ausgeführte-erweiterungen)
zusammengefasst.

| Skript | Zweck | Nachweis |
|---|---|---|
| [`scripts/New-OrganisationStructure.ps1`](scripts/New-OrganisationStructure.ps1) | OU-Baum `Corp` mit Benutzer-, Computer-, Gruppen- und Servicekonten-OUs, vier Sicherheitsgruppen | `C:\Logs\ou3.log` |
| [`scripts/New-SecurityPolicies.ps1`](scripts/New-SecurityPolicies.ps1) | GPOs für Bildschirmsperre (15 min), SMB-Signatur und RDP-Leerlaufzeitlimit; FGPP für `GG-IT-Admin` | `C:\Logs\gpo3.log`, `C:\Logs\gpo5.log`, `docs/evidence/gpresult-testgp.txt` |
| [`scripts/Backup-SystemState.ps1`](scripts/Backup-SystemState.ps1) | Systemstatussicherung per `wbadmin` auf `E:\Backup` | `E:\Backup\systemstate-backup.log`, `E:\Backup\WindowsImageBackup\DC01` |

```powershell
# 1) Struktur (unterstützt -WhatIf)
.\New-OrganisationStructure.ps1

# 2) GPOs und FGPP (setzt die OUs aus Schritt 1 voraus)
.\New-SecurityPolicies.ps1

# 3) Systemstatus sichern (Volume-Root, kein Ordner; D: ist das CD-ROM-Laufwerk)
.\Backup-SystemState.ps1 -BackupTarget E:\Backup
```

**GPRESULT-Nachweis (17.12.2026):** Für das Testkonto `CORP\testgp` (`OU=Benutzer,OU=Corp`) wurde ein reales RSoP-Logging per `gpresult /user corp\testgp /scope user /v` erzeugt ([`docs/evidence/gpresult-testgp.txt`](docs/evidence/gpresult-testgp.txt)). Der Bericht zeigt `GPO-Benutzer-Bildschirmsperre` als angewendetes Benutzer-GPO sowie die Registry-Werte `ScreenSaverIsSecure=1` und `ScreenSaveTimeOut=900` (15 Minuten). Das Testkonto wurde danach entfernt.

**Weiter offen:** `gpresult /h` als HTML-Report (der Kommandozeilenaufruf mit `/h` lieferte "The parameter is incorrect"; der Textreport wurde erzeugt) und ein Restore-Test der Systemstatussicherung. Der Restore wurde nicht durchgeführt und wird nicht behauptet.

---

## 6. Verifikation und Testprotokoll

### Heraufstufung

![Install-ADDSForest](images/install-adds-forest-success.png)

*Abbildung 1: `Install-ADDSForest` — Validierung abgeschlossen, Erstellung der
Gesamtstruktur gestartet*

Der Hinweis

```
A delegation for this server cannot be created because the authoritative
parent zone cannot be found ...
```

ist bei einer **neuen Gesamtstruktur erwartet**: Für `corp.local` existiert
keine übergeordnete Zone, an die delegiert werden könnte. Die Meldung ist
eine Information, kein Fehler — solange die Namensauflösung ausschließlich
innerhalb der Domäne stattfindet.

### Status nach dem Neustart

![SConfig](images/sconfig-domain-verification.png)

*Abbildung 2: `SConfig`-Dashboard — Computername `DC01`, Domäne `corp.local`*

### Netzwerkkonfiguration (statisch)

![Statische IP](images/ip-konfiguration-statisch.png)

*Abbildung 3: `DHCP = Disabled`, feste Adresse `192.168.1.18`, Gateway
`192.168.1.1`, Computername `DC01`*

### Dienste, Namensauflösung und Freigaben

![Dienste und DNS](images/dienste-dns-sysvol.png)

*Abbildung 4: `Get-Service` — NTDS, DNS und Netlogon laufen; `nslookup
corp.local` liefert `192.168.1.18`; SYSVOL und NETLOGON sind freigegeben*

### dcdiag

![dcdiag](images/dcdiag-kerntests.png)

*Abbildung 5: `dcdiag`-Kerntests — Connectivity, Advertising, Services und
DnsBasic: alle `BESTANDEN`*

Ein vollständiger Lauf `dcdiag /q` meldet zusätzlich einen Fehler im Test
`SystemLog`:

![dcdiag SystemLog](images/dcdiag-systemlog-hinweis.png)

*Abbildung 6: `SystemLog`-Test — EventID 6008/41, „unexpected shutdown“*

**Einordnung:** Die VM wurde während der Arbeit hart aus- und wieder
eingeschaltet (VirtualBox-Snapshot `before-ad-expansion`). Windows
protokolliert das als EventID 6008 („previous system shutdown was
unexpected“) und 41. Der Test `SystemLog` wertet solche Ereignisse als
Fehler, obwohl Active Directory davon nicht betroffen ist. Die AD-Kerntests
bestehen unabhängig davon. Der Zustand ist damit erklärt, nicht behoben —
ein sauberer Shutdown-Zyklus würde die Meldung aus dem Bewertungszeitraum
entfernen; geprüft wurde das hier nicht.

### Testprotokoll

| # | Testfall | Erwartet | Ergebnis | Status |
|---|---|---|---|---|
| T1 | Rolle AD-Domain-Services installieren | erfolgreich | Installation ohne Fehler | ✅ bestanden |
| T2 | Gesamtstruktur `corp.local` erzeugen | Heraufstufung startet | Validierung erfolgreich, Warnung zur DNS-Delegation erwartet | ✅ bestanden |
| T3 | Computername nach Neustart | `DC01` | `SConfig` und `$env:COMPUTERNAME` → `DC01` | ✅ bestanden |
| T4 | Domäne aktiv | `corp.local` | `Get-ADDomain`: `DNSRoot = corp.local`, `NetBIOSName = CORP` | ✅ bestanden |
| T5 | Dienste laufen | NTDS, DNS, Netlogon, KDC aktiv | alle vier `Running` | ✅ bestanden |
| T6 | DNS-Server des DC | eigene Adresse | `DNS-Srv = 127.0.0.1` | ✅ bestanden |
| T7 | DNS-Auflösung der Domäne | A-Record für `corp.local` | `nslookup` → `192.168.1.18` | ✅ bestanden |
| T8 | SYSVOL/NETLOGON | beide freigegeben | `Get-SmbShare` listet beide | ✅ bestanden |
| T9 | Anmeldung | `CORP\Administrator` | `whoami` → `corp\administrator` | ✅ bestanden |
| T10 | `dcdiag`-Kerntests | keine Fehler | Connectivity, Advertising, Services, DnsBasic `BESTANDEN` | ✅ bestanden |
| T11 | `dcdiag` SystemLog | keine Fehler | EventID 6008/41 nach unsauberem Ausschalten | ⚠️ erklärt |
| T12 | OU-Struktur | OU-Baum und Gruppen | `ou3.log`: 8 OUs, 4 Gruppen | ✅ bestanden |
| T13 | GPOs | drei GPOs und Verknüpfungen | `gpo3.log`: alle vorhanden | ✅ bestanden |
| T14 | FGPP | `FGPP-IT-Admin` | `gpo5.log`: angelegt und zugewiesen | ✅ bestanden |
| T15 | Systemstatussicherung | Sicherung auf `E:\Backup` | Exit-Code 0, Version `12/17/2026-00:05`, Restore offen | ✅ bestanden |

**Bewertung:** Bereitstellung (T1–T4), Betrieb (T5–T9), AD-Gesundheit (T10)
und die Erweiterungen (T12–T15) sind belegt. Einzige Abweichung ist der
`SystemLog`-Test (T11); die Ursache ist dokumentiert und betrifft Active
Directory nicht.

**CI-Prüfung:** GitHub Actions parst alle fünf PowerShell-Skripte bei jedem
Push. Der Lauf für Bereitstellung und Prüfskript war erfolgreich (Lauf
49111715490); die Erweiterungsskripte werden seit dem 14.12. mitgeparst.

---

## 7. Typische Fehler und Hinweise

| Symptom | Häufige Ursache |
|---|---|
| Heraufstufung bricht bei der Vorprüfung ab | DNS zeigt nicht auf den Server selbst |
| `Install-ADDSForest` meldet „Domain already exists“ | Name kollidiert mit erreichbarer Domäne im Netz |
| Anmeldung `corp.local` schlägt fehl, `CORP\Administrator` funktioniert | DNS-Suffix oder SRV-Record fehlt |
| Server startet nach der Heraufstufung nicht sauber | zu wenig RAM (unter 2 GB) oder zu kleine Systempartition |
| `dcdiag` meldet Zeitfehler | Zeitsynchronisation zum externen NTP fehlt |
| `dcdiag` meldet `SystemLog`-Fehler (EventID 6008/41) | VM wurde hart ausgeschaltet oder neu gestartet |
| SYSVOL wird nicht freigegeben | DFS-Replikation noch nicht initialisiert, einige Minuten warten |

**Merksätze:**

- AD ohne DNS ist nicht möglich — DNS zuerst prüfen, dann AD.
- Nach jeder Heraufstufung: **neu starten**, bevor der Status geprüft wird.
- Ein Domänencontroller braucht eine **feste Adresse** und sich selbst als
  DNS-Server; beides ist hier geprüft (`DHCP = Disabled`,
  `DNS-Srv = 127.0.0.1`).

---

## 8. Sicherheitsbewertung und Grenzen

### Was das Projekt leistet

- Zentrale Authentifizierung über Kerberos statt lokaler Konten
- Server Core: minimale Angriffsfläche, keine GUI-Dienste
- DSRM-Passwort nicht im Skript, sondern interaktiv gesetzt
- Wiederholbare Bereitstellung: weniger Tippfehler, weniger Abweichungen

### Grenzen

| Punkt | Bewertung |
|---|---|
| Nur ein DC | kein Ausfallschutz, alle FSMO-Rollen auf einem Server |
| Domäne `corp.local` | `.local` kollidiert mit mDNS (Bonjour/Avahi) und ist für Produktion nicht empfehlenswert |
| Keine DNS-Delegation | Namensauflösung nur innerhalb der Domäne |
| GPO-Wirkung nur als Text-RSoP belegt | `gpresult /scope user /v` zeigt angewendetes Benutzer-GPO; HTML-`/h`-Aufruf war parameterfehlerhaft |
| Keine getestete Wiederherstellung | Sicherung erstellt, Restore nicht geübt |
| Kein Monitoring | Ausfall wird nicht automatisch erkannt |
| Kein LAPS / Tiering | FGPP ist umgesetzt, lokale Admin-Kennwörter bleiben statisch |

> **Zur Domäne `corp.local`:** Für ein Labor ist der Name üblich und
> funktioniert. In Produktion verwendet man eine **Subdomäne einer eigenen,
> öffentlich registrierten Domain** (z. B. `ad.example.com`), damit die
> Namensauflösung eindeutig bleibt und keine Kollision mit mDNS entsteht.
> Der Name wurde hier bewusst **nicht** nachträglich geändert, weil eine
> Umbenennung einer Gesamtstruktur ein eigenes, risikoreiches Projekt ist.

---

## 9. Erweiterungsmöglichkeiten

| Maßnahme | Nutzen |
|---|---|
| Zweiter DC + DNS | Ausfallsicherheit, Replikation |
| HTML-`gpresult /h` / RSoP-HTML sauber erzeugen | zusätzlicher Report-Nachweis (Textreport liegt bereits vor) |
| LAPS | lokale Administratorkennwörter zufällig und verwaltet |
| Restore-Test der Systemstatussicherung | Wiederherstellung nach Datenverlust nachweisen |
| Zeitsynchronisation auf externen NTP | korrekte Kerberos-Tickets |
| Monitoring (z. B. Zabbix, Prometheus) | Ausfälle früh erkennen |
| DHCP mit AD-Autorisierung | zentrale IP-Verwaltung ohne rogue DHCP |

---

## 10. Fazit und Reflexion

Die Gesamtstruktur `corp.local` läuft auf einem Server Core mit `DC01` als
Domänencontroller und DNS-Server. Die Heraufstufung verlief erfolgreich; die
Warnung zur DNS-Delegation ist bei einer neuen Gesamtstruktur korrekt und
wurde nicht als Fehler fehlinterpretiert.

**Fachlich gelernt:**

- Active Directory ist ohne korrektes DNS nicht funktionsfähig.
- Server Core verlangt Disziplin: `SConfig` und PowerShell statt Klicken.
- Die Reihenfolge ist bindend: Name → Netzwerk → Rolle → Heraufstufung.
- Warnungen muss man **einordnen** können, statt sie wegzuklicken.

**Methodisch gelernt:**

- Ein Skript, das den Ist-Zustand prüft, ist mehr wert als eine
  Befehlssammlung.
- Einrichtung ist nicht gleich Nachweis: Erst Dienste, DNS und `dcdiag`
  belegen einen gesunden Domänencontroller.
- Grenzen offen zu benennen ist Teil der Dokumentation, nicht ihr Gegenteil.

**Verbesserungspotenzial:** zweiter DC, Restore-Test der Systemstatussicherung, sauberer HTML-Export für `gpresult /h` (Text-RSoP liegt vor), LAPS, Monitoring.

---

## 11. Dateien

| Datei | Inhalt |
|---|---|
| `scripts/Deploy-DomainController.ps1` | Wiederholbare Bereitstellung des DC |
| `scripts/Test-DomainController.ps1` | Read-only-Prüfung und Bericht |
| `scripts/New-OrganisationStructure.ps1` | OU-Baum und Beispielgruppen (ausgeführt) |
| `scripts/New-SecurityPolicies.ps1` | GPOs und FGPP (ausgeführt) |
| `scripts/Backup-SystemState.ps1` | Systemstatussicherung per `wbadmin` (ausgeführt) |
| `docs/Projektdokumentation.md` | Ausführliche Projektdokumentation |
| `images/install-adds-forest-success.png` | Nachweis: Heraufstufung |
| `images/sconfig-domain-verification.png` | Nachweis: Computername und Domäne |
| `images/ip-konfiguration-statisch.png` | Nachweis: statische Adresse, `DHCP = Disabled` |
| `images/dienste-dns-sysvol.png` | Nachweis: Dienste, DNS-Auflösung, Freigaben |
| `images/dcdiag-kerntests.png` | Nachweis: `dcdiag`-Kerntests bestanden |
| `images/dcdiag-systemlog-hinweis.png` | Nachweis: `SystemLog`-Meldung und Ursache |

---

## 12. Quellen

- Microsoft Learn: *Install-ADDSForest*
- Microsoft Learn: *Active Directory Domain Services Overview*
- Microsoft Learn: *Windows Server Core* und *SConfig*
- Microsoft Learn: *dcdiag* und *Directory Services Restore Mode*
- Microsoft: *Best Practices for Active Directory Domain Names*

---

## Lizenz

MIT — siehe [LICENSE](LICENSE).
