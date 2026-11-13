<#
.SYNOPSIS
  Genera {workspace}-knowledge y {workspace}.code-workspace en la raíz de un workspace.
.DESCRIPTION
  Idempotente: no sobrescribe contenido del usuario existente. Usa las plantillas del power.
  Excepción: los archivos gestionados por el power (hook session-start-sugerencias.json) se sincronizan
  (se actualizan si difieren de la plantilla) para propagar las actualizaciones del power.
  Crea también tasks/INDEX.md, plans/INDEX.md y tests/INDEX.md (seguimiento, steering 03).
  Si el INDEX.md falta o está vacío, lo crea; y en toda ejecución agrega una fila por cada .md existente de la carpeta
  que aún no tenga fila (sin tocar filas ni otros archivos). Los .md sin frontmatter se listan como abierto/pendiente y se avisa.
.PARAMETER WorkspaceRoot
  Carpeta raíz del workspace (contiene los proyectos como subcarpetas).
.PARAMETER Name
  Nombre lógico del workspace (estable y compartido, p. ej. 'sostenibilidad'; no el de la carpeta local de cada quien).
  Por defecto: si la raíz ya contiene exactamente un `*-knowledge`, se reutiliza su prefijo; si hay varios, falla pidiendo -Name;
  si no hay ninguno, se usa el nombre de la carpeta raíz (con aviso).
.PARAMETER Projects
  Subcarpetas que son proyectos. Por defecto, se detectan las subcarpetas visibles (excepto cualquier *-knowledge, node_modules).
.PARAMETER ProjectNames
  Hashtable carpeta -> nombre legible, p. ej. @{ 'sostenibilidad-workspace' = 'Workspace & Gobernanza' }.
.PARAMETER Open
  Abre el .code-workspace en una nueva ventana de Kiro.
.PARAMETER Replace
  Recarga la ventana actual de Kiro (`kiro --reuse-window`) con el .code-workspace.
.PARAMETER NoOpen
  Omite la apertura o recarga de la ventana de Kiro (comportamiento por defecto).
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$WorkspaceRoot,
  [string]$Name,
  [string[]]$Projects,
  [hashtable]$ProjectNames = @{},
  [switch]$Open,
  [switch]$Replace,
  [switch]$NoOpen
)
$ErrorActionPreference = 'Stop'
$powerRoot = Split-Path -Parent $PSScriptRoot
$tplDir = Join-Path $powerRoot 'templates'
$root = (Resolve-Path -LiteralPath $WorkspaceRoot).Path
if (-not $Name) {
  # El nombre lógico del workspace sale del proyecto de conocimiento compartido (git), no de la carpeta local.
  $existing = @(Get-ChildItem -LiteralPath $root -Directory -Force |
    Where-Object { $_.Name -like '*-knowledge' -and $_.Name -notlike '.*' })
  if ($existing.Count -eq 1) {
    $Name = $existing[0].Name -replace '-knowledge$', ''
    Write-Host "Reutilizando proyecto de conocimiento existente: $($existing[0].Name) (nombre lógico '$Name')."
  } elseif ($existing.Count -gt 1) {
    throw "Hay varios proyectos *-knowledge en '$root' ($($existing.Name -join ', ')). Indica cuál con -Name <nombre-logico>."
  } else {
    $Name = Split-Path -Leaf $root
    Write-Warning "No hay *-knowledge en '$root'. Se usa el nombre de la carpeta ('$Name'). Si el conocimiento se compartirá por git, usa un nombre lógico estable con -Name <nombre-logico>."
  }
}
$kName = "$Name-knowledge"
$kDir = Join-Path $root $kName

if (-not $Projects) {
  $Projects = Get-ChildItem -LiteralPath $root -Directory |
    Where-Object { $_.Name -notlike '.*' -and $_.Name -notlike '*-knowledge' -and $_.Name -ne 'node_modules' } |
    ForEach-Object Name
}
$Projects = @($Projects)
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Write-IfMissing([string]$Path, [string]$Content) {
  if (Test-Path -LiteralPath $Path) { Write-Host "Existe, se omite: $Path"; return }
  New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
  [IO.File]::WriteAllText($Path, $Content, $utf8)
  Write-Host "Creado: $Path"
}
# Archivos gestionados por el power (p. ej. hooks): se crean si faltan y se SOBRESCRIBEN si difieren de la plantilla,
# para que una actualización del power se propague. Nunca usar para contenido del usuario.
function Sync-Managed([string]$Path, [string]$Content) {
  if (Test-Path -LiteralPath $Path) {
    $current = [IO.File]::ReadAllText($Path, $utf8)
    if ($current -eq $Content) { Write-Host "Al día: $Path"; return }
    [IO.File]::WriteAllText($Path, $Content, $utf8)
    Write-Host "Actualizado desde el power: $Path"
    return
  }
  New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
  [IO.File]::WriteAllText($Path, $Content, $utf8)
  Write-Host "Creado: $Path"
}
function Expand([string]$Text, [hashtable]$Vars) {
  foreach ($k in $Vars.Keys) { $Text = $Text.Replace("{{$k}}", $Vars[$k]) }
  $Text
}
function Get-Display([string]$Folder) {
  if ($ProjectNames.ContainsKey($Folder)) { $ProjectNames[$Folder] } else { $Folder }
}

# 1. Esqueleto del proyecto de conocimiento (Kiro lee .kiro/ de cada raíz)
$skel = Join-Path $tplDir 'knowledge'
New-Item -ItemType Directory -Force $kDir | Out-Null
foreach ($rel in '.kiro\steering', 'docs', 'tasks', 'plans', 'tests') {
  New-Item -ItemType Directory -Force (Join-Path $kDir $rel) | Out-Null
}
foreach ($keep in 'tasks\.gitkeep', 'plans\.gitkeep', 'tests\.gitkeep') {
  $p = Join-Path $kDir $keep
  if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType File $p | Out-Null }
}

# 1b. INDEX.md iniciales de seguimiento (tasks, plans, tests); no sobrescribe
function Get-FrontValue([string[]]$Lines, [string]$Key) {
  $m = $Lines | Select-String -Pattern "^$Key\s*:\s*([^#\r\n]*)" | Select-Object -First 1
  if ($m) { $m.Matches[0].Groups[1].Value.Trim() } else { '' }
}
function Update-Index([string]$Sec) {
  $tplIdx = Get-Content -Raw -Encoding UTF8 (Join-Path $skel "$Sec\INDEX.md")
  $idxPath = Join-Path $kDir "$Sec\INDEX.md"
  if (-not (Test-Path -LiteralPath $idxPath) -or -not (Get-Content -Raw -Encoding UTF8 -LiteralPath $idxPath)) {
    [IO.File]::WriteAllText($idxPath, $tplIdx, $utf8)
    Write-Host "Creado: $idxPath"
  } else { Write-Host "Existe, se omite: $idxPath" }
  $content = Get-Content -Raw -Encoding UTF8 -LiteralPath $idxPath
  $rows = @()
  $files = Get-ChildItem -LiteralPath (Join-Path $kDir $Sec) -File -Filter '*.md' |
    Where-Object { $_.Name -ne 'INDEX.md' } | Sort-Object Name
  foreach ($f in $files) {
    if ($content -match "(?m)^\|\s*$([regex]::Escape($f.Name))\s*\|") { continue }
    $lines = @(Get-Content -Encoding UTF8 -LiteralPath $f.FullName)
    $hasFront = ($lines.Count -gt 0 -and $lines[0].Trim() -eq '---')
    $front = @(); $bodyStart = 0
    if ($hasFront) {
      $end = -1
      for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim() -eq '---') { $end = $i; break } }
      if ($end -gt 0) { $front = $lines[1..($end - 1)]; $bodyStart = $end + 1 } else { $hasFront = $false }
    }
    $estado = Get-FrontValue $front 'estado'; $rama = Get-FrontValue $front 'rama'; $prom = Get-FrontValue $front 'promover'
    if (-not $hasFront) {
      Write-Warning "Sin frontmatter: $($f.FullName). Se lista como abierto/pendiente; agrega el frontmatter (templates/seguimiento-frontmatter.md)."
    }
    if (-not $estado) { $estado = 'abierto' }
    if (-not $prom) { $prom = 'pendiente' }
    if (-not $rama) { $rama = '-' }
    $summary = ''
    foreach ($l in $lines[$bodyStart..($lines.Count - 1)]) {
      if ($l.Trim()) { $summary = ($l.Trim() -replace '^#+\s*', ''); break }
    }
    $cell = { param($s) ($s -replace '\|', '/') }
    $rows += "| $(& $cell $f.Name) | $(& $cell $estado) | $(& $cell $rama) | $(& $cell $prom) | $(& $cell $summary) |"
  }
  if ($rows) {
    $sep = if ($content.EndsWith("`n")) { '' } else { "`n" }
    [IO.File]::WriteAllText($idxPath, $content + $sep + (($rows -join "`n") + "`n"), $utf8)
    Write-Host "Índice poblado ($($rows.Count) filas): $idxPath"
  }
}
foreach ($sec in 'tasks', 'plans', 'tests') { Update-Index $sec }

# 2. Steering de arquitectura del workspace (semilla del power + inclusion: always).
#    Las reglas de trabajo (00) NO se copian: viven solo en el power.
$raw = Get-Content -Raw -Encoding UTF8 (Join-Path $powerRoot 'steering\01-arquitectura-semilla.md')
$body = [regex]::Replace($raw, '^---\r?\n.*?\r?\n---\r?\n', '', 'Singleline')
Write-IfMissing (Join-Path $kDir '.kiro\steering\01-arquitectura-y-contexto.md') "---`ninclusion: always`n---`n$body"
# 2b. Hook SessionStart (sugerencias al iniciar sesión, steering 04): gestionado por el power, se sincroniza en cada ejecución
Sync-Managed (Join-Path $kDir '.kiro\hooks\session-start-sugerencias.json') (Get-Content -Raw -Encoding UTF8 (Join-Path $tplDir 'hooks\session-start-sugerencias.json'))
# 2c. MCP semilla SOLO a nivel workspace (.kiro/settings/mcp.json); nunca global. No sobrescribe.
Write-IfMissing (Join-Path $kDir '.kiro\settings\mcp.json') (Get-Content -Raw -Encoding UTF8 (Join-Path $tplDir 'mcp.template.json'))
# 2d. .gitignore del proyecto de conocimiento: la config MCP no se versiona; no sobrescribe
Write-IfMissing (Join-Path $kDir '.gitignore') ".kiro/settings/mcp.json`n.env`n.env.*`n"
# 3. docs por proyecto
$projLines = @()
foreach ($p in $Projects) {
  $d = Join-Path $kDir "docs\$p"
  foreach ($sub in 'arquitectura', 'decisiones') {
    New-Item -ItemType Directory -Force (Join-Path $d $sub) | Out-Null
    $k = Join-Path $d "$sub\.gitkeep"
    if (-not (Test-Path -LiteralPath $k)) { New-Item -ItemType File $k | Out-Null }
  }
  $g = Get-Content -Raw -Encoding UTF8 (Join-Path $skel 'docs\_plantilla-proyecto\glosario.md')
  Write-IfMissing (Join-Path $d 'glosario.md') (Expand $g @{ PROJECT = (Get-Display $p) })
  $projLines += "- **$(Get-Display $p)** (``../$p``): ``docs/$p/``"
}
if (-not $projLines) { $projLines = @('_Sin proyectos detectados todavía._') }

# 4. README del proyecto de conocimiento
$readme = Get-Content -Raw -Encoding UTF8 (Join-Path $skel 'README.md')
Write-IfMissing (Join-Path $kDir 'README.md') (Expand $readme @{ WORKSPACE = $Name; PROJECTS_LIST = ($projLines -join "`n") })

# 5. .code-workspace junto al proyecto de conocimiento (no dentro)
$folders = ($Projects | ForEach-Object {
  ",`n    {`n      `"name`": $((Get-Display $_) | ConvertTo-Json -Compress),`n      `"path`": $($_ | ConvertTo-Json -Compress)`n    }"
}) -join ''
$tpl = Get-Content -Raw -Encoding UTF8 (Join-Path $tplDir 'workspace.code-workspace.tpl')
$ws = (Expand $tpl @{ WORKSPACE = $Name }).Replace('__PROJECT_FOLDERS__', $folders)
$null = $ws | ConvertFrom-Json   # valida JSON antes de escribir
Write-IfMissing (Join-Path $root "$Name.code-workspace") $ws
Write-Host "Listo: $kDir"

# 6. Abrir / Recargar el .code-workspace en Kiro solo si se solicita explícitamente (-Open o -Replace)
$wsFile = Join-Path $root "$Name.code-workspace"
if (($Open -or $Replace) -and -not $NoOpen) {
  $kiroCmd = Get-Command kiro -ErrorAction SilentlyContinue
  if (-not $kiroCmd) {
    $kiroFallback = Join-Path $env:LOCALAPPDATA 'Programs\Kiro\bin\kiro.cmd'
    if (Test-Path -LiteralPath $kiroFallback) {
      $kiroCmd = [PSCustomObject]@{ Source = $kiroFallback }
    }
  }
  if ($kiroCmd) {
    # Si se especificó explícitamente -Open pero no -Replace, abre en ventana nueva
    if ($Open -and -not $Replace) {
      & $kiroCmd.Source $wsFile
      Write-Host "Abriendo en nueva ventana de Kiro: $wsFile"
    } else {
      & $kiroCmd.Source --reuse-window $wsFile
      Write-Host "Recargando la ventana actual de Kiro con el workspace: $wsFile"
    }
  } else {
    Write-Warning "No se encontró el comando 'kiro' en el PATH. Abre manualmente: File > Open Workspace from File > $wsFile"
  }
} else {
  Write-Host "Proyecto de conocimiento generado exitosamente en: $kDir"
  Write-Host "Archivo de workspace generado: $wsFile"
  Write-Host "Para recargar la ventana con este workspace: kiro --reuse-window `"$wsFile`""
}
