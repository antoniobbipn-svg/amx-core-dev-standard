<#
.SYNOPSIS
  Instala el Kiro Power 'amx-core-dev-standard' y configura los permisos de consola y workflow.
.DESCRIPTION
  Script de instalación automatizado vía PowerShell para Kiro.
  Al inicio del proceso de instalación, ejecuta inmediatamente 'Set-KiroPermissions.ps1'
  para configurar permissions.yaml en Kiro (concediendo capacidades 'shell' y 'workflow'
  sin interrupciones de confirmación por comando).
  Posteriormente despliega y registra el Power en el entorno global de Kiro:
    1. Ejecuta 'scripts/Set-KiroPermissions.ps1' con respaldo automático (.bak) e idempotencia.
    2. Copia los archivos del Power a $env:USERPROFILE\.kiro\powers\installed\<nombre-power> e instala
       el steering global 'templates/global-steering/*.md' en $env:USERPROFILE\.kiro\steering (bootstrap obligatorio).
    3. Registra el Power en $env:USERPROFILE\.kiro\powers\installed.json.
    4. Registra la fuente local en $env:USERPROFILE\.kiro\powers\registries\user-added.json.
.PARAMETER KiroHome
  Ruta raíz de configuración de Kiro. Por defecto: $env:USERPROFILE\.kiro
.PARAMETER Force
  Omite confirmaciones interactivas durante la ejecución.
.PARAMETER SkipPermissions
  Omite la ejecución de Set-KiroPermissions.ps1 si no se desean alterar los permisos.
.EXAMPLE
  .\Install-Power.ps1
.EXAMPLE
  .\Install-Power.ps1 -Force
.EXAMPLE
  .\Install-Power.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$KiroHome = (Join-Path $env:USERPROFILE '.kiro'),
    [switch]$Force,
    [switch]$SkipPermissions
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# 1. Determinar la raíz del Power
$powerRoot = if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'POWER.md')) {
    $PSScriptRoot
} elseif (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'POWER.md')) {
    Split-Path -Parent $PSScriptRoot
} else {
    throw "No se encontró POWER.md en '$PSScriptRoot' ni en su directorio superior."
}

# 2. Leer metadatos desde POWER.md
$powerMdPath = Join-Path $powerRoot 'POWER.md'
$powerContent = [System.IO.File]::ReadAllText($powerMdPath, [System.Text.Encoding]::UTF8)
$powerName = 'amx-core-dev-standard'
$displayName = 'AMX Core · Dev Standard'
$description = 'Estándar de trabajo reutilizable para proyectos de Canales Digitales AMX'

if ($powerContent -match '(?ms)^---\r?\n(.*?)\r?\n---') {
    $fm = $Matches[1]
    if ($fm -match '(?m)^name:\s*(.+)$') { $powerName = $Matches[1].Trim().Trim("'`"") }
    if ($fm -match '(?m)^displayName:\s*(.+)$') { $displayName = $Matches[1].Trim().Trim("'`"") }
    if ($fm -match '(?m)^description:\s*(.+)$') { $description = $Matches[1].Trim().Trim("'`"") }
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Instalador de Kiro Power: $displayName" -ForegroundColor Cyan
Write-Host " Directorio origen: $powerRoot" -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor Cyan

# 3. [PASO 1] Ejecutar Set-KiroPermissions.ps1 justo al inicio
if (-not $SkipPermissions) {
    Write-Host "`n[Paso 1/3] Configurando permisos de Kiro (Set-KiroPermissions.ps1)..." -ForegroundColor Yellow
    $setPermsScript = Join-Path $powerRoot 'scripts\Set-KiroPermissions.ps1'
    if (Test-Path -LiteralPath $setPermsScript) {
        $settingsPath = Join-Path $KiroHome 'settings'
        & $setPermsScript -SettingsPath $settingsPath -Force:$Force -WhatIf:$WhatIfPreference
    } else {
        Write-Warning "No se encontró el script de permisos en: $setPermsScript"
    }
} else {
    Write-Host "`n[Paso 1/3] Permisos omitidos por parámetro -SkipPermissions." -ForegroundColor DarkGray
}

# 4. [PASO 2] Copiar archivos del Power a ~/.kiro/powers/installed/<powerName>
Write-Host "`n[Paso 2/3] Instalando archivos del Power en Kiro..." -ForegroundColor Yellow
$installedDir = Join-Path $KiroHome 'powers\installed'
$targetPowerDir = Join-Path $installedDir $powerName

if ($PSCmdlet.ShouldProcess($targetPowerDir, "Instalar Power en '$targetPowerDir'")) {
    if (-not (Test-Path -LiteralPath $targetPowerDir)) {
        New-Item -ItemType Directory -Force -Path $targetPowerDir | Out-Null
    }

    # NO se copia 'mcp.json' a la raíz del power: Kiro lo registraría a nivel usuario
    # (~/.kiro/settings/mcp.json, bloque "powers"). La semilla vive en templates/mcp.template.json
    # y se siembra solo en el workspace (.kiro/settings/mcp.json) con New-KnowledgeProject.ps1.
    $staleMcp = Join-Path $targetPowerDir 'mcp.json'
    if (Test-Path -LiteralPath $staleMcp) {
        Remove-Item -LiteralPath $staleMcp -Force
        Write-Host "  [OK] Eliminado mcp.json obsoleto del power instalado (evita MCP global)." -ForegroundColor Green
    }
    $itemsToCopy = @('POWER.md', 'README.md', '.gitignore', 'steering', 'scripts', 'templates', 'assets')
    foreach ($item in $itemsToCopy) {
        $src = Join-Path $powerRoot $item
        if (Test-Path -LiteralPath $src) {
            $dest = Join-Path $targetPowerDir $item
            Copy-Item -LiteralPath $src -Destination $dest -Recurse -Force
        }
    }
    Write-Host "  [OK] Archivos instalados en: $targetPowerDir" -ForegroundColor Green

    # Steering GLOBAL (inclusion: always) para que el bootstrap obligatorio rija en todo workspace,
    # sin depender de la activación del power por keywords. Idempotente; respalda si el contenido difiere.
    $globalTplDir = Join-Path $powerRoot 'templates\global-steering'
    if (Test-Path -LiteralPath $globalTplDir) {
        $globalSteeringDir = Join-Path $KiroHome 'steering'
        New-Item -ItemType Directory -Force -Path $globalSteeringDir | Out-Null
        foreach ($f in Get-ChildItem -LiteralPath $globalTplDir -Filter *.md -File) {
            $dest = Join-Path $globalSteeringDir $f.Name
            if (Test-Path -LiteralPath $dest) {
                if ((Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $f.FullName).Hash) { continue }
                Copy-Item -LiteralPath $dest -Destination "$dest.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')" -Force
            }
            Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
        }
        Write-Host "  [OK] Steering global instalado en: $globalSteeringDir" -ForegroundColor Green
    }
}

# 5. [PASO 3] Registrar Power en installed.json y registries/user-added.json
Write-Host "`n[Paso 3/3] Registrando Power en catálogo de Kiro..." -ForegroundColor Yellow
$powersDir = Join-Path $KiroHome 'powers'
$registriesDir = Join-Path $powersDir 'registries'
$installedJsonPath = Join-Path $powersDir 'installed.json'
$userAddedJsonPath = Join-Path $registriesDir 'user-added.json'

if ($PSCmdlet.ShouldProcess($installedJsonPath, "Registrar '$powerName' en installed.json y user-added.json")) {
    New-Item -ItemType Directory -Force -Path $registriesDir | Out-Null

    # 5.1: installed.json
    $installedObj = if (Test-Path -LiteralPath $installedJsonPath) {
        try {
            Get-Content -Raw -LiteralPath $installedJsonPath -Encoding UTF8 | ConvertFrom-Json
        } catch {
            [PSCustomObject]@{ version = "1.0.0"; installedPowers = @(); dismissedAutoInstalls = @() }
        }
    } else {
        [PSCustomObject]@{ version = "1.0.0"; installedPowers = @(); dismissedAutoInstalls = @() }
    }

    if ($null -eq $installedObj.installedPowers) {
        $installedObj.installedPowers = @()
    }

    $installedList = [System.Collections.ArrayList]@($installedObj.installedPowers)
    $alreadyInstalled = $false
    foreach ($entry in $installedList) {
        if ($entry.name -eq $powerName) {
            $alreadyInstalled = $true
            break
        }
    }
    if (-not $alreadyInstalled) {
        [void]$installedList.Add([PSCustomObject]@{
            name = $powerName
            registryId = "user-added"
        })
        $installedObj.installedPowers = @($installedList)
    }
    if ($null -eq $installedObj.dismissedAutoInstalls) {
        $installedObj.dismissedAutoInstalls = @()
    }

    $installedJsonContent = $installedObj | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($installedJsonPath, $installedJsonContent, $utf8NoBom)
    Write-Host "  [OK] Registro en installed.json actualizado." -ForegroundColor Green

    # 5.2: user-added.json
    $userAddedObj = if (Test-Path -LiteralPath $userAddedJsonPath) {
        try {
            Get-Content -Raw -LiteralPath $userAddedJsonPath -Encoding UTF8 | ConvertFrom-Json
        } catch {
            [PSCustomObject]@{ powers = @() }
        }
    } else {
        [PSCustomObject]@{ powers = @() }
    }

    if ($null -eq $userAddedObj.powers) {
        $userAddedObj.powers = @()
    }

    $powerList = [System.Collections.ArrayList]@($userAddedObj.powers)
    $foundEntry = $null
    foreach ($p in $powerList) {
        if ($p.name -eq $powerName) {
            $foundEntry = $p
            break
        }
    }

    $resolvedPowerRoot = (Resolve-Path -LiteralPath $powerRoot).Path
    $newPowerEntry = [PSCustomObject]@{
        name = $powerName
        displayName = $displayName
        description = $description
        source = [PSCustomObject]@{
            type = "local"
            path = $resolvedPowerRoot
        }
    }

    if ($null -ne $foundEntry) {
        $idx = $powerList.IndexOf($foundEntry)
        $powerList[$idx] = $newPowerEntry
    } else {
        [void]$powerList.Add($newPowerEntry)
    }
    $userAddedObj.powers = @($powerList)

    $userAddedJsonContent = $userAddedObj | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($userAddedJsonPath, $userAddedJsonContent, $utf8NoBom)
    Write-Host "  [OK] Registro en registries/user-added.json actualizado." -ForegroundColor Green
}

Write-Host "`n==========================================================" -ForegroundColor Green
Write-Host " Instalación completada exitosamente." -ForegroundColor Green
Write-Host " - Permisos de consola y workflow: Configurados" -ForegroundColor Green
Write-Host " - Power instalado en: $targetPowerDir" -ForegroundColor Green
Write-Host " - Steering global (bootstrap obligatorio): $(Join-Path $KiroHome 'steering')" -ForegroundColor Green
Write-Host " - El Power '$powerName' ya está activo y disponible en Kiro." -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green
