<#
.SYNOPSIS
    Stellt einen Windows Server 2022 Core als ersten Domänencontroller einer
    neuen Gesamtstruktur bereit.

.DESCRIPTION
    Das Skript ist bewusst wiederholbar (idempotent) aufgebaut: Es prüft vor
    jedem Schritt den Ist-Zustand und führt nur die Aktionen aus, die noch
    fehlen. Ein Neustart nach dem Umbenennen des Computers wird erkannt und
    das Skript kann anschließend einfach erneut gestartet werden.

    Ablauf:
      1. Vorprüfungen (Betriebssystem, Administratorrechte, bereits DC?)
      2. Computername auf den Zielnamen setzen (Neustart erforderlich)
      3. Statische IPv4-Konfiguration und DNS setzen
      4. Rolle AD-Domain-Services installieren
      5. Gesamtstruktur über Install-ADDSForest erzeugen
      6. Neustart

.PARAMETER ComputerName
    Zielname des Servers. Standard: DC01

.PARAMETER DomainName
    DNS-Name der neuen Gesamtstruktur. Standard: corp.local

.PARAMETER NetbiosName
    NetBIOS-Name der Domäne. Standard: CORP

.PARAMETER IpAddress
    Statische IPv4-Adresse des Servers. Standard: 192.168.10.10

.PARAMETER PrefixLength
    Präfixlänge des Netzes. Standard: 24

.PARAMETER DefaultGateway
    Standardgateway. Standard: 192.168.10.1

.PARAMETER InterfaceAlias
    Name des Netzwerkadapters. Standard: Ethernet

.PARAMETER LogPath
    Protokolldatei. Standard: C:\Logs\Deploy-DC01.log

.EXAMPLE
    .\Deploy-DomainController.ps1

.EXAMPLE
    .\Deploy-DomainController.ps1 -IpAddress 10.0.0.10 -PrefixLength 24 `
        -DefaultGateway 10.0.0.1 -DomainName intern.example.com

.NOTES
    Muss in einer PowerShell mit erhöhten Rechten laufen.
    Getestet mit Windows Server 2022 Standard/Datacenter (Server Core),
    VirtualBox, 1 vCPU, 2 GB RAM.
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [string]$ComputerName     = 'DC01',
    [string]$DomainName       = 'corp.local',
    [string]$NetbiosName      = 'CORP',
    [string]$IpAddress        = '192.168.10.10',
    [byte]  $PrefixLength     = 24,
    [string]$DefaultGateway   = '192.168.10.1',
    [string]$InterfaceAlias   = 'Ethernet',
    [string]$LogPath          = 'C:\Logs\Deploy-DC01.log'
)

$ErrorActionPreference = 'Stop'

# --------------------------------------------------------------------------
# Hilfsfunktionen
# --------------------------------------------------------------------------
function Write-Step {
    param([string]$Text)
    Write-Host ''
    Write-Host ('=' * 70) -ForegroundColor DarkGray
    Write-Host "  $Text" -ForegroundColor Cyan
    Write-Host ('=' * 70) -ForegroundColor DarkGray
}

function Test-IsDomainController {
    # DomainRole 4 = Backup-DC, 5 = Primary-DC
    (Get-CimInstance -ClassName Win32_ComputerSystem).DomainRole -ge 4
}

# --------------------------------------------------------------------------
# Protokollierung starten
# --------------------------------------------------------------------------
$logDir = Split-Path -Path $LogPath -Parent
if (-not (Test-Path -Path $logDir)) {
    New-Item -Path $logDir -ItemType Directory -Force | Out-Null
}
Start-Transcript -Path $LogPath -Append | Out-Null

try {
    Write-Step 'Vorprüfungen'

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    Write-Host "Betriebssystem : $($os.Caption) (Build $($os.BuildNumber))"
    Write-Host "Computername   : $env:COMPUTERNAME"
    Write-Host "Domäne         : $((Get-CimInstance -ClassName Win32_ComputerSystem).Domain)"

    if ($os.Caption -notlike '*Server*') {
        throw 'Dieses Skript ist für Windows Server vorgesehen.'
    }

    if (Test-IsDomainController) {
        Write-Host 'Der Server ist bereits Domänencontroller – keine Aktion nötig.' -ForegroundColor Green
        return
    }

    # ----------------------------------------------------------------------
    # Schritt 2: Computername
    # ----------------------------------------------------------------------
    if ($env:COMPUTERNAME -ne $ComputerName) {
        Write-Step "Computername wird von '$env:COMPUTERNAME' auf '$ComputerName' gesetzt"

        $pendingRename = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' |
            Select-Object -ExpandProperty ComputerName

        if ($pendingRename -eq $ComputerName) {
            throw "Der Computername ist bereits auf '$ComputerName' gesetzt, aber der Neustart steht noch aus. Bitte neu starten und das Skript erneut ausführen."
        }

        Rename-Computer -NewName $ComputerName -Force
        Write-Host 'Umbenennung vorgemerkt.' -ForegroundColor Yellow
        Write-Host 'Bitte den Server neu starten und das Skript erneut ausführen.' -ForegroundColor Yellow
        return
    }

    # ----------------------------------------------------------------------
    # Schritt 3: Netzwerk
    # ----------------------------------------------------------------------
    Write-Step 'Netzwerkkonfiguration prüfen und setzen'

    $adapter = Get-NetAdapter -Name $InterfaceAlias -ErrorAction SilentlyContinue
    if (-not $adapter) {
        $adapter = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1
    }
    if (-not $adapter) {
        throw 'Kein aktiver Netzwerkadapter gefunden.'
    }
    Write-Host "Adapter        : $($adapter.Name) ($($adapter.InterfaceDescription))"

    $existingIp = Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -ne '127.0.0.1' } |
        Select-Object -First 1

    if ($existingIp -and $existingIp.IPAddress -eq $IpAddress) {
        Write-Host "IP-Adresse     : $IpAddress bereits gesetzt" -ForegroundColor Green
    }
    else {
        Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        Get-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue

        New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress $IpAddress `
            -PrefixLength $PrefixLength -DefaultGateway $DefaultGateway | Out-Null
        Write-Host "IP-Adresse     : $IpAddress/$PrefixLength (GW $DefaultGateway) gesetzt" -ForegroundColor Green
    }

    # Der DC ist später selbst DNS-Server.
    Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses '127.0.0.1'
    Write-Host 'DNS-Server     : 127.0.0.1 gesetzt' -ForegroundColor Green

    # ----------------------------------------------------------------------
    # Schritt 4: Rolle installieren
    # ----------------------------------------------------------------------
    Write-Step 'Rolle AD-Domain-Services installieren'

    $feature = Get-WindowsFeature -Name AD-Domain-Services
    if ($feature.Installed) {
        Write-Host 'Rolle ist bereits installiert.' -ForegroundColor Green
    }
    else {
        $result = Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools
        if (-not $result.Success) {
            throw 'Die Installation der Rolle AD-Domain-Services ist fehlgeschlagen.'
        }
        Write-Host 'Rolle installiert.' -ForegroundColor Green
    }

    # ----------------------------------------------------------------------
    # Schritt 5: Gesamtstruktur erzeugen
    # ----------------------------------------------------------------------
    Write-Step "Gesamtstruktur '$DomainName' erzeugen"

    $safeModePassword = Read-Host -Prompt 'Passwort für den Wiederherstellungsmodus (DSRM)' -AsSecureString

    $forestParams = @{
        DomainName                    = $DomainName
        DomainNetbiosName             = $NetbiosName
        ForestMode                    = 'Win2022'
        DomainMode                    = 'Win2022'
        InstallDns                    = $true
        CreateDnsDelegation           = $false
        DatabasePath                  = 'C:\Windows\NTDS'
        LogPath                       = 'C:\Windows\NTDS'
        SysvolPath                    = 'C:\Windows\SYSVOL'
        NoRebootOnCompletion          = $false
        Force                         = $true
        SafeModeAdministratorPassword = $safeModePassword
    }

    Write-Host "Domäne         : $DomainName (NetBIOS $NetbiosName)" -ForegroundColor Gray
    Write-Host 'Hinweis        : Die Warnung zur DNS-Delegation ist bei einer neuen' -ForegroundColor DarkYellow
    Write-Host '                 Gesamtstruktur normal, weil keine Elternzone existiert.' -ForegroundColor DarkYellow

    Install-ADDSForest @forestParams

    Write-Host ''
    Write-Host 'Gesamtstruktur erstellt. Der Server startet in Kürze neu.' -ForegroundColor Green
}
catch {
    Write-Host ''
    Write-Host "FEHLER: $($_.Exception.Message)" -ForegroundColor Red
    throw
}
finally {
    Stop-Transcript | Out-Null
}
