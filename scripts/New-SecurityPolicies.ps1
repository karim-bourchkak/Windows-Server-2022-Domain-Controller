<#
.SYNOPSIS
    Legt Beispiel-Gruppenrichtlinien und eine feingranulare Passwortrichtlinie an.

.DESCRIPTION
    Erstellt drei GPOs (Bildschirmsperre, SMB-Signatur, RDP-Zeitlimit), verknÃ¼pft
    sie mit den OUs aus New-OrganisationStructure.ps1 und legt eine
    Password Settings Object (FGPP) fÃ¼r die Gruppe GG-IT-Admin an.

    Alle Einstellungen sind bewusst konservativ und idempotent: vorhandene GPOs
    werden aktualisiert, vorhandene VerknÃ¼pfungen nicht doppelt erstellt.

    STATUS: Dieses Skript ist vorbereitet, aber noch nicht auf der Labor-VM
    ausgefÃ¼hrt. Es wurde bisher nur syntaktisch geprÃ¼ft (CI). Die AusfÃ¼hrung
    erfordert einen DomÃ¤nencontroller mit RSAT und DomÃ¤nen-Administratorrechte.

.EXAMPLE
    .\New-SecurityPolicies.ps1

.NOTES
    Die FGPP gilt zusÃ¤tzlich zur DomÃ¤nen-Passwortrichtlinie und hat Vorrang fÃ¼r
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
        Write-Step "verknÃ¼pft:  $GpoName -> $TargetDn"
        return
    }
    if ($PSCmdlet.ShouldProcess($TargetDn, "GPO $GpoName verknÃ¼pfen")) {
        New-GPLink -Name $GpoName -Target $TargetDn | Out-Null
        Write-Step "verknÃ¼pft:  $GpoName -> $TargetDn"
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
    -Comment 'SMB-Signatur fÃ¼r Server- und Clientdienst erzwingen'

Set-RegistryPolicy -GpoName $gpoSmb `
    -Key 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' `
    -ValueName 'RequireSecuritySignature' -Value 1
Set-RegistryPolicy -GpoName $gpoSmb `
    -Key 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters' `
    -ValueName 'EnableSecuritySignature' -Value 1

# --- GPO 3: RDP-Sitzung nach 15 Minuten Leerlauf trennen ------------------
$gpoRdp = New-GpoIfMissing -Name 'GPO-Computer-RDP-Zeitlimit' `
    -Comment 'Getrennte RDP-Sitzungen nach 15 Minuten InaktivitÃ¤t beenden'

Set-RegistryPolicy -GpoName $gpoRdp `
    -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' `
    -ValueName 'MaxIdleTime' -Value 900000
Set-RegistryPolicy -GpoName $gpoRdp `
    -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services' `
    -ValueName 'fResetBroken' -Value 1

# --- VerknÃ¼pfung mit den OUs ---------------------------------------------
$usersDn = "OU=Benutzer,OU=Corp,$domainDn"
$computersDn = "OU=Computer,OU=Corp,$domainDn"
$groupsDn = "OU=Gruppen,OU=Corp,$domainDn"

foreach ($dn in @($usersDn, $computersDn, $groupsDn)) {
    if (-not (Get-ADOrganizationalUnit -Identity $dn -ErrorAction SilentlyContinue)) {
        throw "OU fehlt: $dn. Zuerst New-OrganisationStructure.ps1 ausfÃ¼hren."
    }
}

Connect-GpoToOu -GpoName $gpoScreen -TargetDn $usersDn
Connect-GpoToOu -GpoName $gpoSmb -TargetDn $computersDn
Connect-GpoToOu -GpoName $gpoRdp -TargetDn $computersDn

# --- Feingranulare Passwortrichtlinie (FGPP) -----------------------------
$psoName = 'FGPP-IT-Admin'
$psoDn = "CN=$psoName,CN=Password Settings Container,CN=System,$domainDn"
$group = Get-ADGroup -Identity 'GG-IT-Admin' -ErrorAction SilentlyContinue
if (-not $group) {
    throw 'Gruppe GG-IT-Admin fehlt. Zuerst New-OrganisationStructure.ps1 ausfÃ¼hren.'
}

$existingPso = Get-ADObject -Identity $psoDn -ErrorAction SilentlyContinue -Properties msDS-PasswordSettingsPrecedence
if (-not $existingPso) {
    if ($PSCmdlet.ShouldProcess($psoName, 'FGPP anlegen')) {
        $container = [ADSI]"LDAP://CN=Password Settings Container,CN=System,$domainDn"
        $pso = $container.Create('msDS-PasswordSettings', "CN=$psoName")

        $day = [TimeSpan]::FromDays(1).Ticks
        $halfHour = [TimeSpan]::FromMinutes(30).Ticks

        $pso.Put('msDS-PasswordSettingsPrecedence', 10)
        $pso.Put('msDS-PasswordReversibleEncryptionEnabled', $false)
        $pso.Put('msDS-PasswordHistoryLength', 24)
        $pso.Put('msDS-PasswordComplexityEnabled', $true)
        $pso.Put('msDS-MinimumPasswordLength', 16)
        $pso.Put('msDS-MinimumPasswordAge', [long](-$day))
        $pso.Put('msDS-MaximumPasswordAge', [long](-42 * $day))
        $pso.Put('msDS-LockoutThreshold', 5)
        $pso.Put('msDS-LockoutObservationWindow', [long](-$halfHour))
        $pso.Put('msDS-LockoutDuration', [long](-$halfHour))
        $pso.PutEx(1, 'msDS-PSOAppliesTo', @($group.DistinguishedName))
        $pso.SetInfo()
        Write-Step "angelegt:  $psoName (16 Zeichen, 24 VerlÃ¤ufe, Sperre nach 5 Versuchen)"
    }
} else {
    Write-Step "vorhanden: $psoName (Precedence $($existingPso.'msDS-PasswordSettingsPrecedence'))"
}

Write-Step 'Fertig. PrÃ¼fen mit "Get-GPO -All" und "Get-ADFineGrainedPasswordPolicy -Filter *".'

