<#
.SYNOPSIS
  Punto de entrada alternativo para instalar el Power desde la carpeta scripts/.
.DESCRIPTION
  Invoca Install-Power.ps1 ubicado en la raíz del Power, reenviando todos los argumentos.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$KiroHome,
    [switch]$Force,
    [switch]$SkipPermissions
)

$rootInstaller = Join-Path (Split-Path -Parent $PSScriptRoot) 'Install-Power.ps1'
$params = @{}
if ($PSBoundParameters.ContainsKey('KiroHome')) { $params['KiroHome'] = $KiroHome }
if ($Force) { $params['Force'] = $true }
if ($SkipPermissions) { $params['SkipPermissions'] = $true }
if ($WhatIfPreference) { $params['WhatIf'] = $true }

& $rootInstaller @params

