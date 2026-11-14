<#
.SYNOPSIS
  Chequeo de solo lectura del workspace y menú rápido de inicio de sesión (sin costo de modelo).
.DESCRIPTION
  Lo invoca el hook SessionStart (tipo 'command') del proyecto de conocimiento. Lo que imprime por stdout
  pasa al contexto del agente. Hace en PowerShell lo que el steering 04 haría con varias lecturas de archivos:
    - estado del steering de arquitectura (semilla o poblado)
    - estado del MCP centralizado (sin imprimir credenciales)
    - conteo de abiertos / promover pendiente en tasks, plans y tests (INDEX.md)
    - permisos de consola (~/.kiro/settings/permissions.yaml)
    - si {workspace}-knowledge está versionado en Git
  y arma el menú a partir de templates/menu.json (editable; se actualiza con el power).
  Nunca modifica nada. Si no encuentra un proyecto de conocimiento, lo indica y termina con código 0.
.PARAMETER KnowledgeDir
  Ruta del proyecto de conocimiento. Por defecto se busca desde el directorio actual (y su padre).
.PARAMETER MenuFile
  Ruta alternativa de menu.json. Por defecto templates/menu.json del power.
#>
[CmdletBinding()]
param(
  [string]$KnowledgeDir,
  [string]$MenuFile
)
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$powerRoot = Split-Path -Parent $PSScriptRoot
if (-not $MenuFile) { $MenuFile = Join-Path $powerRoot 'templates\menu.json' }
$userHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { [Environment]::GetFolderPath('UserProfile') }

# 1. Localizar el proyecto de conocimiento (cwd, sus hijos o el directorio padre)
function Find-KnowledgeDir {
  $here = (Get-Location).Path
  $starts = @($here)
  $parent = Split-Path -Parent $here
  if ($parent) { $starts += $parent }
  foreach ($s in $starts) {
    if ((Split-Path -Leaf $s) -like '*-knowledge' -and (Test-Path -LiteralPath (Join-Path $s '.kiro'))) { return $s }
    $c = @(Get-ChildItem -LiteralPath $s -Directory -Force |
      Where-Object { $_.Name -like '*-knowledge' -and (Test-Path -LiteralPath (Join-Path $_.FullName '.kiro')) })
    if ($c.Count -ge 1) { return $c[0].FullName }
  }
  return $null
}
# 1b. Permisos de consola: OK solo si permissions.yaml permite TODO lo que pide el estándar:
#     shell: allow y workflow: allow con match replace_remaining. Se evalúa por regla (bloque "- capability:").
function Get-PermissionsStatus {
  $r = [PSCustomObject]@{ Shell = $false; Workflow = $false; Ok = $false }
  $pp = Join-Path $userHome '.kiro\settings\permissions.yaml'
  if (-not (Test-Path -LiteralPath $pp)) { return $r }
  $txt = Get-Content -Raw -Encoding UTF8 -LiteralPath $pp
  if (-not $txt) { return $r }
  # Una regla por bloque: separa en cada "- capability:" (soporta comentarios y orden de claves distinto)
  $blocks = [regex]::Split($txt, '(?m)^\s*-\s+(?=capability\s*:)') | Where-Object { $_ -match '^\s*capability\s*:' }
  foreach ($b in $blocks) {
    $clean = ($b -split "`n" | ForEach-Object { ($_ -replace '\s+#.*$', '') }) -join "`n"
    if ($clean -match '(?m)^\s*capability\s*:\s*shell\s*$' -and $clean -match '(?m)^\s*effect\s*:\s*allow\s*$') {
      # Un shell allow con match restringido no cuenta como "permitir todo"
      if ($clean -notmatch '(?m)^\s*match\s*:') { $r.Shell = $true }
    }
    if ($clean -match '(?m)^\s*capability\s*:\s*workflow\s*$' -and $clean -match '(?m)^\s*effect\s*:\s*allow\s*$' -and $clean -match 'replace_remaining') {
      $r.Workflow = $true
    }
  }
  $r.Ok = ($r.Shell -and $r.Workflow)
  return $r
}
$perm = Get-PermissionsStatus
$permOk = $perm.Ok
$permTxt = if ($permOk) { 'configurados (shell y workflow permitidos; NO ofrezcas modificarlos)' }
           else { "pendientes (shell=$(if ($perm.Shell) {'ok'} else {'falta'}), workflow=$(if ($perm.Workflow) {'ok'} else {'falta'})); ofrece Set-KiroPermissions.ps1" }

$k = if ($KnowledgeDir) { $KnowledgeDir } else { Find-KnowledgeDir }
if (-not $k -or -not (Test-Path -LiteralPath $k)) {
  Write-Output '[AMX-SESSION-MENU v1] No se encontró un proyecto {workspace}-knowledge junto al workspace. Aplica el Flujo de Onboarding de 00-amx-bootstrap-obligatorio.'
  Write-Output "- Permisos de consola: $permTxt"
  Write-Output '- Si los permisos están configurados, OMITE la pregunta de permisos del onboarding y pasa directo a la pregunta de BD.'
  exit 0
}
$workspace = (Split-Path -Leaf $k) -replace '-knowledge$', ''

# 1c. ¿Ya está abierto el workspace multi-raíz? El .code-workspace declara el knowledge como PRIMERA raíz,
#     así que si el directorio actual es el propio {workspace}-knowledge, la ventana ya está sobre el workspace.
$cwdNow = (Get-Location).Path
$ventanaAbierta = ((Split-Path -Leaf $cwdNow) -like '*-knowledge') -and (Test-Path -LiteralPath (Join-Path $cwdNow '.kiro'))

# 2. Hechos del workspace
$facts = @{ siempre = $true }

# 2a. Steering de arquitectura: semilla si conserva el marcador o secciones "_Pendiente"
$arqPath = Join-Path $k '.kiro\steering\01-arquitectura-y-contexto.md'
$facts.arquitecturaSemilla = $true
if (Test-Path -LiteralPath $arqPath) {
  $t = Get-Content -Raw -Encoding UTF8 -LiteralPath $arqPath
  $facts.arquitecturaSemilla = [bool](($t -match '<master\|main>') -or ($t -match '_Pendiente'))
}
# Contratos OpenAPI y pruebas de API: solo se sugieren cuando la arquitectura ya no es semilla (Regla 17)
$facts.arquitecturaPoblada = (-not $facts.arquitecturaSemilla)

# 2b. MCP centralizado (solo nombres y estado; nunca valores)
$mcpActivos = @(); $mcpSinConfig = @(); $mcpOff = @()
$mcpPath = Join-Path $k '.kiro\settings\mcp.json'
if (Test-Path -LiteralPath $mcpPath) {
  $j = $null
  try { $j = Get-Content -Raw -Encoding UTF8 -LiteralPath $mcpPath | ConvertFrom-Json } catch { }
  if ($j -and $j.mcpServers) {
    foreach ($p in $j.mcpServers.PSObject.Properties) {
      $txt = $p.Value | ConvertTo-Json -Depth 8 -Compress
      if ($txt -match '\$\{[A-Z0-9_]+\}') { $mcpSinConfig += $p.Name }
      elseif ($p.Value.disabled -eq $true) { $mcpOff += $p.Name }
      else { $mcpActivos += $p.Name }
    }
  }
}
$facts.mcpPendiente = ($mcpActivos.Count -eq 0)

# 2c. Seguimiento: filas de INDEX.md (| Archivo | Estado | Rama | Promover | Resumen |)
$abiertas = 0; $promover = 0
foreach ($sec in 'tasks', 'plans', 'tests') {
  $ip = Join-Path $k "$sec\INDEX.md"
  if (-not (Test-Path -LiteralPath $ip)) { continue }
  foreach ($line in (Get-Content -Encoding UTF8 -LiteralPath $ip)) {
    if ($line -notmatch '^\s*\|') { continue }
    $cells = @($line.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
    if ($cells.Count -lt 4 -or $cells[0] -eq 'Archivo' -or $cells[0] -match '^-+$') { continue }
    if ($cells[1] -eq 'abierto') { $abiertas++ }
    if ($cells[3] -eq 'pendiente') { $promover++ }
  }
}
$facts.seguimientoPendiente = (($abiertas + $promover) -gt 0)

# 2d. Permisos de consola (calculados arriba en Get-PermissionsStatus)
$facts.permisosPendientes = (-not $permOk)

# 2e. Git del knowledge
$facts.knowledgeSinGit = (-not (Test-Path -LiteralPath (Join-Path $k '.git')))

# 3. Menú desde menu.json
$menu = $null
try { $menu = Get-Content -Raw -Encoding UTF8 -LiteralPath $MenuFile | ConvertFrom-Json } catch { }
if (-not $menu) {
  Write-Output "[AMX-SESSION-MENU v1] No se pudo leer el menú ($MenuFile). Usa el chequeo de 04-inicio-de-sesion.md."
  exit 0
}
function Expand-Text([string]$s) {
  $s.Replace('{abiertas}', "$abiertas").Replace('{promover}', "$promover").Replace('{workspace}', $workspace)
}
$visibles = @()
foreach ($it in $menu.items) {
  $cond = if ($it.condicion) { [string]$it.condicion } else { 'siempre' }
  if (-not $facts[$cond]) { continue }
  $texto = Expand-Text ([string]$it.texto)
  if ($it.notas) {
    foreach ($n in $it.notas.PSObject.Properties) {
      if ($facts[$n.Name]) { $texto += " ($($n.Value))" }
    }
  }
  $visibles += [PSCustomObject]@{ Grupo = [string]$it.grupo; Texto = $texto; Accion = (Expand-Text ([string]$it.accion)) }
}

# 4. Salida (stdout -> contexto del agente)
$out = New-Object System.Collections.Generic.List[string]
$out.Add('[AMX-SESSION-MENU v1] Contexto generado por el hook SessionStart (sin costo de modelo).')
$out.Add('El chequeo de inicio ya se hizo: NO releas mcp.json, los INDEX.md ni permissions.yaml, y no repitas el chequeo en mensajes posteriores.')
$out.Add('')
$out.Add('INSTRUCCIONES DE PRESENTACIÓN')
$out.Add('- Si el primer mensaje del usuario es un saludo o no trae una petición concreta: responde únicamente con el bloque MENÚ, tal cual, en español.')
$out.Add('- Si trae una petición concreta: atiéndela (respetando la Regla 10.1 si la modalidad no es clara) y al final agrega una línea: Escribe "menú" para ver las opciones rápidas.')
$out.Add('- Cuando el usuario elija un número, ejecuta la ACCIÓN correspondiente sin mostrarla. Si escribe "menú", muestra de nuevo el bloque MENÚ.')
$out.Add('- Si el usuario elige una opción cuyo power no puedes activar, dilo claramente en vez de improvisar.')
$out.Add('')
$out.Add('ESTADO (solo para ti; no lo muestres completo)')
$out.Add("- Workspace: $workspace | Conocimiento: $k")
$out.Add("- Arquitectura: $(if ($facts.arquitecturaSemilla) { 'semilla (sin análisis previo)' } else { 'poblada' })")
$out.Add("- MCP: activos [$($mcpActivos -join ', ')] | sin configurar [$($mcpSinConfig -join ', ')] | desactivados [$($mcpOff -join ', ')]")
$out.Add("- Seguimiento: $abiertas abiertos, $promover con promover pendiente")
$out.Add("- Permisos de consola: $permTxt")
$out.Add("- Ventana: $(if ($ventanaAbierta) { 'el workspace multi-raíz YA está abierto; NO ofrezcas recargar ni reabrir la ventana' } else { 'abierta sobre una carpeta que no es el workspace multi-raíz; si el .code-workspace existe, ofrece abrirlo una sola vez (kiro --reuse-window)' })")
$out.Add("- Git del knowledge: $(if ($facts.knowledgeSinGit) { 'sin versionar' } else { 'versionado' })")
$out.Add('')
$out.Add('MENÚ (muéstralo tal cual)')
$out.Add([string]$menu.saludo)
$out.Add('')
$n = 0; $grupoActual = $null
foreach ($v in $visibles) {
  if ($v.Grupo -ne $grupoActual) {
    $grupoActual = $v.Grupo
    $titulo = $menu.grupos.$grupoActual
    if ($titulo) { $out.Add(''); $out.Add([string]$titulo) }
  }
  $n++
  $out.Add("$n. $($v.Texto)")
}
$out.Add('')
$out.Add('Responde con el número de la opción.')
$out.Add('')
$out.Add('ACCIONES (solo para ti; no las muestres)')
$n = 0
foreach ($v in $visibles) { $n++; $out.Add("$n -> $($v.Accion)") }

Write-Output ($out -join "`n")
exit 0
