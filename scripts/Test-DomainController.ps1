<#
.SYNOPSIS
    Prüft einen Domänencontroller read-only und erzeugt einen Nachweisbericht.

.DESCRIPTION
    Das Skript ändert nichts. Es sammelt die relevanten Prüfungen für einen
    frisch erstellten Domänencontroller und schreibt das Ergebnis zusätzlich
    in eine Textdatei (Standard: C:\Logs\DC-Verification-<Datum>.txt).

    Geprüft werden:
      - Computername, Domäne, DomainRole
      - Dienste: NTDS, DNS, Netlogon, KDC, W32Time
      - Gesamtstruktur und Domäne (Modus, NetBIOS-Name)
      - Erreichbarkeit des DC über DNS
      - SYSVOL- und NETLOGON-Freigabe
      - Ergebnis von dcdiag (nur Haupttests)

.PARAMETER ReportPath
    Zielpfad des Berichts. Ohne Angabe wird ein Dateiname mit Zeitstempel
    unter C:\Logs erzeugt.

.EXAMPLE
    .\Test-DomainController.ps1
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$ReportPath
)

$ErrorActionPreference = 'Continue'

if (-not $ReportPath) {
    $ReportPath = Join-Path -Path 'C:\Logs' -ChildPath ("DC-Verification-{0:yyyyMMdd-HHmm}.txt" -f (Get-Date))
}

$reportDir = Split-Path -Path $ReportPath -Parent
if (-not (Test-Path -Path $reportDir)) {
    New-Item -Path $reportDir -ItemType Directory -Force | Out-Null
}

function Write-Section {
    param([string]$Title)
    Write-Host ''
    Write-Host "--- $Title ---" -ForegroundColor Cyan
}

function Invoke-Check {
    param(
        [string]$Title,
        [scriptblock]$Script
    )
    Write-Section $Title
    try {
        & $Script
    }
    catch {
        Write-Host "  Fehler: $($_.Exception.Message)" -ForegroundColor Red
    }
}

$output = [System.Collections.Generic.List[string]]::new()
function Add-Line {
    param([string]$Text)
    $output.Add($Text)
    Write-Host $Text
}

Write-Host "Prüfbericht Domänencontroller - $(Get-Date -Format 'dd.MM.yyyy HH:mm')" -ForegroundColor White

Invoke-Check 'System' {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    Add-Line ("Computername : {0}" -f $cs.Name)
    Add-Line ("Domäne       : {0}" -f $cs.Domain)
    Add-Line ("DomainRole   : {0}  (5 = Primary DC)" -f $cs.DomainRole)
    Add-Line ("OS           : {0}" -f (Get-CimInstance -ClassName Win32_OperatingSystem).Caption)
}

Invoke-Check 'Dienste' {
    foreach ($name in 'NTDS', 'DNS', 'Netlogon', 'KDC', 'W32Time') {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($svc) {
            Add-Line ("{0,-10} : {1}" -f $name, $svc.Status)
        }
        else {
            Add-Line ("{0,-10} : nicht vorhanden" -f $name)
        }
    }
}

Invoke-Check 'Domäne und Gesamtstruktur' {
    Import-Module ActiveDirectory -ErrorAction Stop
    $domain = Get-ADDomain
    $forest = Get-ADForest
    Add-Line ("DNS-Name     : {0}" -f $domain.DNSRoot)
    Add-Line ("NetBIOS      : {0}" -f $domain.NetBIOSName)
    Add-Line ("DomainMode   : {0}" -f $domain.DomainMode)
    Add-Line ("ForestMode   : {0}" -f $forest.ForestMode)
    Add-Line ("PDC-Emulator : {0}" -f $domain.PDCEmulator)
}

Invoke-Check 'DNS-Auflösung' {
    $domainDns = (Get-ADDomain).DNSRoot
    Resolve-DnsName -Name $domainDns -ErrorAction Stop |
        Select-Object Name, Type, IPAddress |
        Format-Table -AutoSize |
        Out-String |
        ForEach-Object { Add-Line $_ }
}

Invoke-Check 'Freigaben' {
    Get-SmbShare -Name 'SYSVOL', 'NETLOGON' -ErrorAction SilentlyContinue |
        Select-Object Name, Path |
        Format-Table -AutoSize |
        Out-String |
        ForEach-Object { Add-Line $_ }
}

Invoke-Check 'dcdiag (Haupttests)' {
    $dcdiag = & dcdiag.exe /test:Connectivity,Advertising,Services,DnsBasic /q 2>&1
    if ([string]::IsNullOrWhiteSpace(($dcdiag | Out-String))) {
        Add-Line 'Alle Haupttests bestanden (keine Fehlerausgabe).'
    }
    else {
        $dcdiag | ForEach-Object { Add-Line $_ }
    }
}

$output | Set-Content -Path $ReportPath -Encoding UTF8
Write-Host ''
Write-Host "Bericht gespeichert: $ReportPath" -ForegroundColor Green
