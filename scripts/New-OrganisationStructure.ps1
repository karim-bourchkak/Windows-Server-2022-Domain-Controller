<#
.SYNOPSIS
    Legt eine einfache Organisationseinheiten-Struktur im Active Directory an.

.DESCRIPTION
    Erstellt unterhalb der Domänenwurzel die OU "Corp" mit Unter-OUs für
    Benutzer, Computer, Gruppen und Servicekonten sowie einige Beispielgruppen.
    Das Skript ist idempotent: vorhandene OUs und Gruppen werden erkannt und
    nicht erneut angelegt.

    Es werden bewusst KEINE Benutzerkonten angelegt. Dafür wären Namen und
    Startpasswörter nötig, die nicht in ein Repository gehören.

.PARAMETER DomainName
    Optionaler DNS-Name der Domäne. Ohne Angabe wird die aktuelle Domäne des
    angemeldeten Kontos verwendet.

.EXAMPLE
    .\New-OrganisationStructure.ps1 -WhatIf

.NOTES
    Muss auf einem Domänencontroller oder einem Rechner mit RSAT
    (ActiveDirectory-Modul) als Domänen-Administrator laufen.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$DomainName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    Write-Host "[OU] $Message" -ForegroundColor Cyan
}

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    throw 'Das PowerShell-Modul ActiveDirectory fehlt. RSAT installieren und erneut starten.'
}

Import-Module ActiveDirectory

if ($DomainName) {
    $domain = Get-ADDomain -Identity $DomainName
} else {
    $domain = Get-ADDomain
}

$domainDn = $domain.DistinguishedName
Write-Step "Domäne: $($domain.DNSRoot) ($domainDn)"

function New-OuIfMissing {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$ParentDn,
        [string]$Description = ''
    )

    $dn = "OU=$Name,$ParentDn"
    $existing = Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Step "vorhanden: $dn"
        return $dn
    }

    if ($PSCmdlet.ShouldProcess($dn, 'OU anlegen')) {
        $params = @{
            Name     = $Name
            Path     = $ParentDn
            ProtectedFromAccidentalDeletion = $true
        }
        if ($Description) { $params['Description'] = $Description }
        New-ADOrganizationalUnit @params | Out-Null
        Write-Step "angelegt:  $dn"
    }
    return $dn
}

# --- Wurzel ---------------------------------------------------------------
$corpDn = New-OuIfMissing -Name 'Corp' -ParentDn $domainDn `
    -Description 'Vom Labor angelegte Struktur (Windows-Portfolio)'

# --- Benutzer -------------------------------------------------------------
$usersDn = New-OuIfMissing -Name 'Benutzer' -ParentDn $corpDn
foreach ($abteilung in 'IT', 'Vertrieb', 'Verwaltung') {
    New-OuIfMissing -Name $abteilung -ParentDn $usersDn | Out-Null
}

# --- Computer -------------------------------------------------------------
$computersDn = New-OuIfMissing -Name 'Computer' -ParentDn $corpDn
foreach ($art in 'Clients', 'Server') {
    New-OuIfMissing -Name $art -ParentDn $computersDn | Out-Null
}

# --- Gruppen und Servicekonten -------------------------------------------
$groupsDn = New-OuIfMissing -Name 'Gruppen' -ParentDn $corpDn
New-OuIfMissing -Name 'Servicekonten' -ParentDn $corpDn | Out-Null

$groups = @(
    @{ Name = 'GG-IT-Admin';      Description = 'Administrative Aufgaben in der IT' },
    @{ Name = 'GG-Vertrieb';      Description = 'Mitarbeiter im Vertrieb' },
    @{ Name = 'GG-Verwaltung';    Description = 'Mitarbeiter in der Verwaltung' },
    @{ Name = 'GG-Client-Admins'; Description = 'Lokale Administration an Clients' }
)

foreach ($group in $groups) {
    $existing = Get-ADGroup -Filter "Name -eq '$($group.Name)'" -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Step "vorhanden: $($group.Name)"
        continue
    }

    if ($PSCmdlet.ShouldProcess($group.Name, 'Gruppe anlegen')) {
        New-ADGroup -Name $group.Name `
            -GroupScope Global `
            -GroupCategory Security `
            -Path $groupsDn `
            -Description $group.Description | Out-Null
        Write-Step "angelegt:  $($group.Name)"
    }
}

Write-Step 'Fertig. Struktur mit "Get-ADOrganizationalUnit -Filter *" prüfen.'
