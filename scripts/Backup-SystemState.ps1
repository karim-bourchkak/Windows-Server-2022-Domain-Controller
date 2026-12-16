<#
.SYNOPSIS
    Sichert den Systemstatus eines Windows-Servers mit wbadmin.

.DESCRIPTION
    Prüft Voraussetzungen, installiert bei Bedarf das Feature
    "Windows-Server-Backup", führt eine Systemstatus-Sicherung auf das
    angegebene Ziel aus und protokolliert Ergebnis und Exit-Code. Optional wird
    eine tägliche Aufgabe im Task Scheduler registriert.

    Der Systemstatus enthält bei einem Domänencontroller u. a. AD DS, SYSVOL,
    Registry, COM+-Datenbank und Startdateien. Eine Sicherung ersetzt keine
    regelmäßige Wiederherstellungsübung.

    STATUS: Auf der Labor-VM DC01 ausgeführt. Die Sicherung wurde unter
    E:\Backup angelegt (WindowsImageBackup\DC01 mit VHDX und Katalog).
    Ein Wiederherstellungstest wurde nicht durchgeführt und wird nicht behauptet.

.PARAMETER BackupTarget
    Lokales Volume-Root oder UNC-Pfad für die Sicherung, z. B. E:\Backup
    oder \\nas01\backup\dc01. Der Pfad muss beschreibbar sein; wbadmin
    erwartet bei lokalen Zielen das Volume-Root (E:), nicht einen Ordner.

.PARAMETER RegisterSchedule
    Registriert eine tägliche Aufgabe "SystemStateBackup" als SYSTEM.

.PARAMETER DailyAt
    Uhrzeit für die geplante Aufgabe, Standard 02:30.

.EXAMPLE
    .\Backup-SystemState.ps1 -BackupTarget E:\Backup

.EXAMPLE
    .\Backup-SystemState.ps1 -BackupTarget \\nas01\backup\dc01 -RegisterSchedule -DailyAt 03:00

.NOTES
    Wiederherstellung: Windows-Wiederherstellungsumgebung starten,
    "Systemabbild-Wiederherstellung" wählen und die Sicherung auswählen. Bei
    einem Domänencontroller anschließend im Directory Services Restore Mode
    (DSRM) prüfen, ob AD DS und SYSVOL konsistent sind.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BackupTarget,
    [switch]$RegisterSchedule,
    [ValidatePattern('^\d{2}:\d{2}$')]
    [string]$DailyAt = '02:30'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    Write-Host "[Backup] $Message" -ForegroundColor Cyan
}

function Write-Log {
    param([string]$Message)
    $line = "{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    if ($script:LogFile) {
        Add-Content -Path $script:LogFile -Value $line -Encoding utf8
    }
}

# --- Voraussetzungen ------------------------------------------------------
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Das Skript benötigt erhöhte Rechte (Als Administrator ausführen).'
}

$os = Get-CimInstance -ClassName Win32_OperatingSystem
if ($os.ProductType -eq 1) {
    throw 'Windows-Server-Backup ist nur auf Windows-Server-Editionen verfügbar.'
}

if (-not (Test-Path -LiteralPath $BackupTarget)) {
    if ($BackupTarget -match '^[A-Za-z]:\\') {
        New-Item -ItemType Directory -Path $BackupTarget -Force | Out-Null
    } else {
        throw "Ziel existiert nicht: $BackupTarget"
    }
}

$script:LogFile = Join-Path $BackupTarget 'systemstate-backup.log'
# wbadmin erwartet als -backupTarget ein Volume-Root (z. B. E:), nicht einen Ordner.
if ($BackupTarget -match '^([A-Za-z]:)\\') {
    $wbTarget = $Matches[1]
} else {
    $wbTarget = $BackupTarget
}
Write-Log "Ziel: $BackupTarget (wbadmin-Volume: $wbTarget)"
Write-Log "Computer: $env:COMPUTERNAME, Betriebssystem: $($os.Caption)"

# Freier Speicher auf dem Ziellaufwerk (nur bei lokalem Laufwerk prüfbar).
if ($BackupTarget -match '^([A-Za-z]):\\') {
    $drive = Get-PSDrive -Name $Matches[1]
    $freeGb = [math]::Round($drive.Free / 1GB, 1)
    Write-Log "Freier Speicher auf $($Matches[1]): $freeGb GB"
    if ($drive.Free -lt 20GB) {
        Write-Warning 'Weniger als 20 GB frei. Systemstatus-Sicherungen können mehrere GB groß werden.'
    }
}

# --- Feature sicherstellen ------------------------------------------------
$feature = Get-WindowsFeature -Name Windows-Server-Backup -ErrorAction SilentlyContinue
if ($feature -and -not $feature.Installed) {
    Write-Log 'Feature Windows-Server-Backup wird installiert.'
    Install-WindowsFeature -Name Windows-Server-Backup -IncludeManagementTools | Out-Null
}

if (-not (Get-Command wbadmin.exe -ErrorAction SilentlyContinue)) {
    throw 'wbadmin.exe nicht gefunden. Feature Windows-Server-Backup prüfen.'
}

# --- Sicherung ausführen --------------------------------------------------
Write-Log 'Starte Systemstatus-Sicherung (wbadmin).'
$arguments = @('start', 'systemstatebackup', "-backupTarget:$wbTarget", '-quiet')
$process = Start-Process -FilePath 'wbadmin.exe' -ArgumentList $arguments -Wait -PassThru -NoNewWindow

if ($process.ExitCode -ne 0) {
    Write-Log "FEHLER: wbadmin beendete sich mit Exit-Code $($process.ExitCode)."
    throw "Systemstatus-Sicherung fehlgeschlagen (Exit-Code $($process.ExitCode))."
}
Write-Log 'Systemstatus-Sicherung erfolgreich beendet (Exit-Code 0).'

# --- Vorhandene Sicherungen anzeigen -------------------------------------
Write-Log 'Vorhandene Sicherungsversionen:'
& wbadmin.exe get versions "-backupTarget:$wbTarget" | ForEach-Object {
    Write-Log $_
}

# --- Optionale tägliche Aufgabe ------------------------------------------
if ($RegisterSchedule) {
    $taskName = 'SystemStateBackup'
    $action = New-ScheduledTaskAction -Execute 'PowerShell.exe' `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -BackupTarget `"$BackupTarget`""
    $trigger = New-ScheduledTaskTrigger -Daily -At $DailyAt
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew

    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
        -Settings $settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null

    Write-Log "Geplante Aufgabe '$taskName' täglich um $DailyAt registriert."
}
