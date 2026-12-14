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
Prüfskript.

**Nicht enthalten:** zweiter Domänencontroller, DHCP, Dateidienste,
Zertifikatsdienste, Monitoring. Für Organisationseinheiten, Gruppenrichtlinien
und Systemstatussicherung liegen Skripte bereit, die aber noch nicht auf der
Labor-VM ausgeführt wurden; sie zählen deshalb nicht als umgesetzt.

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
- `../scripts/Test-DomainController.ps1` (ausgeführt)
- `../scripts/New-OrganisationStructure.ps1` (vorbereitet, nicht ausgeführt)
- `../scripts/New-SecurityPolicies.ps1` (vorbereitet, nicht ausgeführt)
- `../scripts/Backup-SystemState.ps1` (vorbereitet, nicht ausgeführt)

Die drei vorbereiteten Skripte sind idempotent und mit Kommentarhilfe
dokumentiert. Sie wurden bisher nur syntaktisch geprüft. Ein Lauf auf dem
Domänencontroller, `gpresult`, `Get-ADFineGrainedPasswordPolicy` und ein
Restore-Test der Systemstatussicherung stehen noch aus und werden hier nicht
als Ergebnis behauptet.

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

**Bewertung:** Bereitstellung, Betrieb und AD-Gesundheit sind belegt. Die
einzige Abweichung ist der `SystemLog`-Test: Er bewertet Ereignisse im
Systemprotokoll, und dort stehen die EventIDs 6008 und 41 aus dem
Laborbetrieb (die VM wurde über VirtualBox hart aus- und eingeschaltet).
Active Directory ist davon nicht betroffen; die vier Kerntests bestehen.

## 9. Fehlersuche

| Beobachtung | Prüfung | Lösung |
|---|---|---|
| Heraufstufung bricht in der Vorprüfung ab | DNS-Server des Servers | DNS auf `127.0.0.1` setzen |
| „Domain already exists“ | erreichbare Domäne im Netz | anderen Domänennamen wählen oder Netz trennen |
| Anmeldung mit UPN schlägt fehl | DNS-Suffix, SRV-Records | `Resolve-DnsName`, `dcdiag /test:dns` |
| Server reagiert nach Neustart nicht | RAM, Festplattenplatz | mindestens 2 GB RAM, ausreichend Platz |
| Zeitweite Fehler in `dcdiag` | Zeitsynchronisation | externen NTP konfigurieren |
| `dcdiag` meldet `SystemLog`-Fehler | EventID 6008/41 im Systemprotokoll | Ursache ist ein hartes Ausschalten der VM, kein AD-Fehler; sauber herunterfahren |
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
| Keine OUs / GPOs | keine einheitlichen Richtlinien | Skripte vorhanden, Ausführung und `gpresult`-Nachweis fehlen |
| Kein LAPS | lokale Administratorkennwörter statisch | LAPS einführen |
| Keine Systemsicherung | Datenverlust bei Defekt | Sicherungsskript vorhanden, Lauf und Restore fehlen |
| Kein Monitoring | Ausfall unbemerkt | Überwachung von NTDS, DNS, Netlogon |

## 12. Fazit und Reflexion

Die Gesamtstruktur `corp.local` ist aufgebaut, der Server `DC01` arbeitet als
Domänencontroller und DNS-Server.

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

**Verbesserungspotenzial:** zweiter DC, Ausführung der vorbereiteten OU-/GPO-
und Backup-Skripte mit echtem Nachweis, LAPS, Monitoring, externe
Zeitsynchronisation.

## 13. Quellen

- Microsoft Learn: *Install-ADDSForest*
- Microsoft Learn: *Active Directory Domain Services*
- Microsoft Learn: *SConfig*
- Microsoft Learn: *dcdiag*
- Microsoft: *Best Practices for Active Directory Domain Names*
