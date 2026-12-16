<#
.SYNOPSIS
    Legt Beispiel-Gruppenrichtlinien und eine feingranulare Passwortrichtlinie an.

.DESCRIPTION
    Erstellt drei GPOs (Bildschirmsperre, SMB-Signatur, RDP-Zeitlimit), verknüpft
    sie mit den OUs aus New-OrganisationStructure.ps1 und legt eine
    Password Settings Object (FGPP) für die Gruppe GG-IT-Admin an.

    Alle Einstellungen sind bewusst konservativ und idempotent: vorhandene GPOs
    werden aktualisiert, vorhandene Verknüpfungen nicht doppelt erstellt.

    STATUS: Auf der Labor-VM DC01 ausgeführt. GPOs, Verknüpfungen und die
    feingranulare Passwortrichtlinie FGPP-IT-Admin sind angelegt (Logs
    C:\Logs\gpo3.log und C:\Logs\gpo5.log). Ein Test mit einem echten
    Benutzerkonto steht aus und wird hier nicht behauptet.

.EXAMPLE
    .\New-SecurityPolicies.ps1

.NOTES
    Die FGPP gilt zusätzlich zur Domänen-Passwortrichtlinie und hat Vorrang für
    Mitglieder der zugewiesenen Gruppe. Ein Test mit einem echten Benutzerkonto
    steht noch aus.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$DomainName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    Write-Host "[GPO] $Message" -ForegroundColor Cyan
}

foreach ($module in 'GroupPolicy', 'ActiveDirectory') {
    if (-not (Get-Module -ListAvailable -Name $module)) {
        throw "Das PowerShell-Modul $module fehlt. RSAT installieren und erneut starten."
    }
}

Import-Module GroupPolicy
Import-Module ActiveDirectory

if ($DomainName) {
    $domain = Get-ADDomain -Identity $DomainName
} else {
    $domain = Get-ADDomain
}
$domainDn = $domain.DistinguishedName

# --- Hilfsfunktionen ------------------------------------------------------
function New-GpoIfMissing {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Comment
    )

    $gpo = Get-GPO -Name $Name -ErrorAction SilentlyContinue
    if ($gpo) {
        Write-Step "vorhanden: $Name"
        return $Name
    }
    if ($PSCmdlet.ShouldProcess($Name, 'GPO anlegen')) {
        New-GPO -Name $Name -Comment $Comment | Out-Null
        Write-Step "angelegt:  $Name"
    }
    return $Name
}

function Set-RegistryPolicy {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$GpoName,
        [Parameter(Mandatory)][string]$Key,
        [Parameter(Mandatory)][string]$ValueName,
        [Parameter(Mandatory)]$Value,
        [ValidateSet('String', 'DWord', 'ExpandString', 'QWord')]
        [string]$Type = 'DWord'
    )

    if ($PSCmdlet.ShouldProcess("$GpoName / $ValueName", 'Registrierungswert setzen')) {
        Set-GPRegistryValue -Name $GpoName -Key $Key -ValueName $ValueName -Type $Type -Value $Value | Out-Null
    }
}

function Connect-GpoToOu {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$GpoName,
        [Parameter(Mandatory)][string]$TargetDn
    )

    $inheritance = Get-GPInheritance -Target $TargetDn
    $alreadyLinked = $inheritance.GpoLinks | Where-Object { $_.DisplayName -eq $GpoName }
    if ($alreadyLinked) {
        Write-Step "verknüpft:  $GpoName -> $TargetDn"
        return
    }
    if ($PSCmdlet.ShouldProcess($TargetDn, "GPO $GpoName verknüpfen")) {
        New-GPLink -Name $GpoName -Target $TargetDn | Out-Null
        Write-Step "verknüpft:  $GpoName -> $TargetDn"
    }
}

# --- GPO 1: Bildschirmsperre nach 15 Minuten ------------------------------
$gpoScreen = New-GpoIfMissing -Name 'GPO-Benutzer-Bildschirmsperre' `
    -Comment 'Bildschirmsperre nach 15 Minuten, Passwort erforderlich'

Set-RegistryPolicy -GpoName $gpoScreen `
    -Key 'HKCU\Control Panel\Desktop' -ValueName 'ScreenSaveTimeOut' `
    -Value '900' -Type String
Set-RegistryPolicy -GpoName $gpoScreen `
    -Key 'HKCU\Control Panel\Desktop' -ValueName 'ScreenSaverIsSecure' `
    -Value '1' -Type String

# --- GPO 2: SMB-Signatur erzwingen ---------------------------------------
$gpoSmb = New-GpoIfMissing -Name 'GPO-Computer-SMB-Signatur' `
    -Comment 'SMB-Signatur für Server- und Clientdienst erzwingen'

Set-RegistryPolicy -GpoName $gpoSmb `
    -Key 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' `
    -ValueName 'RequireSecuritySignature' -Value 1
Set-RegistryPolicy -GpoName $gpoSmb `
    -Key 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' `
    -ValueName 'EnableSecuritySignature' -Value 1

# --- GPO 3: RDP-Sitzung nach 15 Minuten Leerlauf trennen ------------------
$gpoRdp = New-GpoIfMissing -Name 'GPO-Computer-RDP-Zeitlimit' `
    -Comment 'Getrennte RDP-Sitzungen nach 15 Minuten Inaktivität beenden'

Set-RegistryPolicy -GpoName $gpoRdp `
    -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' `
    -ValueName 'MaxIdleTime' -Value 900000
Set-RegistryPolicy -GpoName $gpoRdp `
    -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' `
    -ValueName 'fResetBroken' -Value 1

# --- Verknüpfung mit den OUs ---------------------------------------------
$usersDn = "OU=Benutzer,OU=Corp,$domainDn"
$computersDn = "OU=Computer,OU=Corp,$domainDn"
$groupsDn = "OU=Gruppen,OU=Corp,$domainDn"

foreach ($dn in @($usersDn, $computersDn, $groupsDn)) {
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
        throw "OU fehlt: $dn. Zuerst New-OrganisationStructure.ps1 ausführen."
    }
}

Connect-GpoToOu -GpoName $gpoScreen -TargetDn $usersDn
Connect-GpoToOu -GpoName $gpoSmb -TargetDn $computersDn
Connect-GpoToOu -GpoName $gpoRdp -TargetDn $computersDn

# --- Feingranulare Passwortrichtlinie (FGPP) -----------------------------
$psoName = 'FGPP-IT-Admin'
$group = Get-ADGroup -Identity 'GG-IT-Admin' -ErrorAction SilentlyContinue
if (-not $group) {
    throw 'Gruppe GG-IT-Admin fehlt. Zuerst New-OrganisationStructure.ps1 ausführen.'
}

$existingPso = Get-ADFineGrainedPasswordPolicy -Filter "Name -eq '$psoName'" -ErrorAction SilentlyContinue
if (-not $existingPso) {
    if ($PSCmdlet.ShouldProcess($psoName, 'FGPP anlegen')) {
        New-ADFineGrainedPasswordPolicy -Name $psoName `
            -Precedence 10 `
            -ComplexityEnabled $true `
            -ReversibleEncryptionEnabled $false `
            -PasswordHistoryCount 24 `
            -MinPasswordLength 16 `
            -MinPasswordAge ([TimeSpan]::FromMinutes(30)) `
            -MaxPasswordAge ([TimeSpan]::FromDays(42)) `
            -LockoutThreshold 5 `
            -LockoutObservationWindow ([TimeSpan]::FromMinutes(30)) `
            -LockoutDuration ([TimeSpan]::FromMinutes(30)) | Out-Null
        Set-ADFineGrainedPasswordPolicy -Identity $psoName `
            -Add @{ 'msDS-PSOAppliesTo' = $group.DistinguishedName } | Out-Null
        Write-Step "angelegt:  $psoName (16 Zeichen, 24 Verläufe, Sperre nach 5 Versuchen)"
    }
} else {
    Write-Step "vorhanden: $psoName (Precedence $($existingPso.Precedence))"
}

Write-Step 'Fertig. Prüfen mit "Get-GPO -All" und "Get-ADFineGrainedPasswordPolicy -Filter *".'

