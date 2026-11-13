<#
.SYNOPSIS
  Configura (OPT-IN) permissions.yaml de Kiro para no pedir aprobacion al ejecutar comandos de consola.
.DESCRIPTION
  Configura permissions.yaml de Kiro para conceder shell y workflow sin confirmaciones.
  Se ejecuta automáticamente al inicio de la instalación con 'Install-Power.ps1',
  o bien durante el bootstrap del workspace previa aprobación del usuario en el chat.
  Concede, sin confirmacion:
    - capability 'shell'    : cualquier comando de consola.
    - capability 'workflow' : con match 'replace_remaining'.
  Comportamiento:
    - Si permissions.yaml no existe, lo crea desde templates/permissions.yaml.
    - Si existe, crea copia permissions.yaml.bak-YYYYMMDD-HHMMSS y FUSIONA de forma textual
      conservadora: solo AGREGA las reglas que falten; nunca borra ni edita las existentes.
    - Admite 'rules: []' (vacio), 'rules:' en bloque o sin la clave, y conserva intactas otras claves de
      primer nivel (p. ej. 'policies:'). Solo se toca la seccion 'rules:'.
    - Idempotente: si ya esta todo cubierto, no cambia nada ni crea copia.
    - Ante cualquier duda (formato no reconocido, reglas shell/workflow con effect distinto de allow)
      NO modifica y muestra instrucciones manuales.
  Revertir: copiar de vuelta el .bak sobre permissions.yaml.
.PARAMETER SettingsPath
  Carpeta de settings de Kiro. Por defecto $env:USERPROFILE\.kiro\settings
.PARAMETER Force
  Omite la confirmacion interactiva (-WhatIf sigue sin escribir).
.EXAMPLE
  & "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -WhatIf
  & "<ruta-del-power>\scripts\Set-KiroPermissions.ps1"
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [string]$SettingsPath = (Join-Path $env:USERPROFILE '.kiro\settings'),
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
if ($Force) { $ConfirmPreference = 'None' }

$template = Join-Path $PSScriptRoot '..\templates\permissions.yaml'
$target = Join-Path $SettingsPath 'permissions.yaml'
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Warning @"
ADVERTENCIA: esto concede permisos amplios a Kiro:
  - shell: ejecutar CUALQUIER comando de consola sin pedir aprobacion.
  - workflow (replace_remaining): sin confirmacion adicional en ese flujo.
Solo continua si lo entiendes y lo deseas. Para revertir, restaura el .bak.
Destino: $target
"@

function Show-Manual($motivo) {
    Write-Warning "No se modifico nada: $motivo"
    Write-Host "Instrucciones manuales: agrega bajo 'rules:' en $target estas reglas (si no existen):"
    Write-Host (Get-Content -Raw $template)
}

# --- Caso 1: no existe -> crear desde plantilla
if (-not (Test-Path -LiteralPath $target)) {
    if ($PSCmdlet.ShouldProcess($target, 'Crear permissions.yaml desde la plantilla')) {
        New-Item -ItemType Directory -Force -Path $SettingsPath | Out-Null
        [System.IO.File]::WriteAllText($target, (Get-Content -Raw $template), $utf8)
        Write-Host "Creado: $target"
        Get-Content $target | ForEach-Object { Write-Host "+ $_" }
    }
    return
}

# --- Caso 2: existe -> analisis conservador
$raw = [System.IO.File]::ReadAllText($target)
$lines = @($raw -split "`r?`n")
if ($lines.Count -gt 0 -and $lines[-1] -eq '') { $lines = $lines[0..($lines.Count - 2)] }

# Claves de primer nivel: se acepta 'rules:' (bloque o '[]' vacio) junto a OTRAS claves (p. ej. 'policies:'),
# que se conservan intactas. Solo se modifica la seccion 'rules:'.
$rulesIdx = -1; $rulesEnd = $lines.Count; $inlineEmpty = $false
for ($i = 0; $i -lt $lines.Count; $i++) {
    $l = $lines[$i]
    if ($l -match '^\s*(#.*)?$') { continue }
    if ($l -match '^\s') { continue }   # contenido indentado de la clave de primer nivel vigente
    if ($l -match '^rules\s*:') {
        if ($rulesIdx -ge 0 -or $l -notmatch '^rules:\s*(\[\s*\])?\s*(#.*)?$') {
            Show-Manual "formato de 'rules:' no reconocido en la linea $($i + 1) ('$l'); se admite bloque o '[]' vacio."; return
        }
        $rulesIdx = $i; $inlineEmpty = [bool]$Matches[1]; continue
    }
    if ($l -match '^[A-Za-z_][\w-]*\s*:') {
        if ($rulesIdx -ge 0 -and $rulesEnd -eq $lines.Count) { $rulesEnd = $i }
        continue
    }
    Show-Manual "formato no reconocido en la linea $($i + 1) ('$l')."; return
}
# Lineas de la seccion rules: (hasta la siguiente clave de primer nivel)
$ruleLines = if ($rulesIdx -ge 0 -and $rulesEnd -gt $rulesIdx + 1) { @($lines[($rulesIdx + 1)..($rulesEnd - 1)]) } else { @() }
if ($inlineEmpty -and @($ruleLines | Where-Object { $_ -notmatch '^\s*(#.*)?$' }).Count -gt 0) {
    Show-Manual "'rules: []' vacio pero con contenido indentado debajo."; return
}

# Separar bloques de reglas
$blocks = @(); $cur = $null; $indent = $null
for ($i = $rulesIdx + 1; $i -lt $rulesEnd -and $rulesIdx -ge 0; $i++) {
    $l = $lines[$i]
    if ($l -match '^\s*(#.*)?$') { continue }
    if ($l -match '^(\s*)-\s+(.*)$') {
        $ind = $Matches[1].Length
        if ($null -eq $indent) { $indent = $ind }
        if ($ind -eq $indent) { $cur = New-Object System.Collections.ArrayList; $blocks += , $cur }
    }
    if ($null -eq $cur) { Show-Manual "contenido inesperado bajo 'rules:' (linea $($i + 1))."; return }
    [void]$cur.Add($l)
}
if ($null -eq $indent) { $indent = 2 }

function Parse-Block($b) {
    $r = @{ capability = $null; effect = $null; match = @(); other = $false }
    $inMatch = $false
    foreach ($l in $b) {
        $t = ($l -replace '#.*$', '').Trim()
        if ($t -match '^-?\s*capability:\s*(\S+)$') { $r.capability = $Matches[1].Trim("'", '"'); $inMatch = $false }
        elseif ($t -match '^-?\s*effect:\s*(\S+)$') { $r.effect = $Matches[1].Trim("'", '"'); $inMatch = $false }
        elseif ($t -match '^-?\s*match:\s*$') { $inMatch = $true }
        elseif ($inMatch -and $t -match '^-\s+(.+)$') { $r.match += $Matches[1].Trim().Trim("'", '"') }
        elseif ($t -ne '') { $r.other = $true }
    }
    $r
}

$parsed = @($blocks | ForEach-Object { Parse-Block $_ })
foreach ($p in $parsed) {
    if ($p.other -or -not $p.capability -or -not $p.effect) {
        Show-Manual 'hay reglas con estructura no reconocida (claves adicionales o match en linea).'; return
    }
}
foreach ($cap in 'shell', 'workflow') {
    if ($parsed | Where-Object { $_.capability -eq $cap -and $_.effect -ne 'allow' }) {
        Show-Manual "ya existe una regla '$cap' con effect distinto de allow; el orden/precedencia podria cambiar su significado."; return
    }
}

$shellOk = [bool]($parsed | Where-Object { $_.capability -eq 'shell' -and $_.effect -eq 'allow' -and $_.match.Count -eq 0 })
$wfOk = [bool]($parsed | Where-Object {
        $_.capability -eq 'workflow' -and $_.effect -eq 'allow' -and ($_.match.Count -eq 0 -or $_.match -contains 'replace_remaining') })

$sp = ' ' * $indent
$add = @()
if (-not $shellOk) { $add += "$sp- capability: shell"; $add += "$sp  effect: allow" }
if (-not $wfOk) {
    $add += "$sp- capability: workflow"; $add += "$sp  effect: allow"
    $add += "$sp  match:"; $add += "$sp    - replace_remaining"
}

if ($add.Count -eq 0) { Write-Host 'Sin cambios: permissions.yaml ya contiene las reglas deseadas.'; return }

if ($rulesIdx -lt 0) {
    # Sin clave 'rules:': se agrega al final, conservando todo lo demas
    $newLines = @($lines) + @('rules:') + $add
} else {
    # Punto de insercion: tras la ultima linea con contenido de la seccion rules (antes de la siguiente clave)
    $insertAt = $rulesIdx + 1
    for ($i = $rulesEnd - 1; $i -gt $rulesIdx; $i--) {
        if ($lines[$i] -notmatch '^\s*(#.*)?$') { $insertAt = $i + 1; break }
    }
    $head = @($lines[0..($insertAt - 1)])
    if ($inlineEmpty) { $head[$rulesIdx] = 'rules:' }   # 'rules: []' -> 'rules:'
    $tail = if ($insertAt -lt $lines.Count) { @($lines[$insertAt..($lines.Count - 1)]) } else { @() }
    $newLines = $head + $add + $tail
}
$newText = ($newLines -join "`n") + "`n"
if ($PSCmdlet.ShouldProcess($target, 'Respaldar y agregar reglas faltantes')) {
    $bak = "$target.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item -LiteralPath $target -Destination $bak
    [System.IO.File]::WriteAllText($target, $newText, $utf8)
    Write-Host "Respaldo: $bak"
    Write-Host "Actualizado: $target. Cambios:"
    $add | ForEach-Object { Write-Host "+ $_" }
    Write-Host "Reglas existentes conservadas sin modificar. Para revertir restaura el .bak."
}
else {
    Write-Host 'Se agregarian (sin escribir):'
    $add | ForEach-Object { Write-Host "+ $_" }
}
