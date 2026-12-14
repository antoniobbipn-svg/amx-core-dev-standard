# Design Document

## Overview

Este diseño implementa los 22 requisitos aprobados de `kiro-credit-tracking`: el power `amx-core-dev-standard` registra el consumo de créditos de Kiro por turno, lo acumula en un histórico propio (CSV con cadena de hashes), lo resume y, de forma opcional, lo envía a un servicio REST. Todo corre en PowerShell (Windows PowerShell 5.1 y PowerShell 7+), sin módulos de terceros y sin invocar modelos.

### Resumen de decisiones clave

| # | Decisión | Alternativa descartada | Motivo |
|---|---|---|---|
| D1 | Cuatro scripts + un módulo compartido `scripts/lib/AmxCredits.psm1` (Export, Send, Summary, y `Get-SessionMenu` ya existente) | Todo en un solo script; dot-sourcing | El módulo se prueba con Pester sin ejecutar scripts, y los tres scripts comparten parseo, CSV y hashing sin duplicar código |
| D2 | Histórico en **un solo** `credits.csv` con reescritura atómica y resello de la cadena | Archivos mensuales; append-only con filas de corrección | Volumen estimado de ~4 MB/año; una sola cadena simplifica `-Verify`; las correcciones append-only obligan a todos los consumidores a deduplicar |
| D3 | Cada fila tiene `row_state` (`provisional` o `final`); solo las provisionales se actualizan | Actualizar siempre todas las filas | Limita la superficie de cambio y hace que una fila ya enviada al servicio casi nunca cambie |
| D4 | Hash encadenado SHA-256 sin clave en v1 (HMAC opcional en v2) | HMAC con la sal local desde v1 | Req. 21.1 acepta la limitación; HMAC añade gestión de clave. Queda como decisión del usuario (ver Riesgos) |
| D5 | Exclusión mutua con `System.Threading.Mutex` nombrado, espera de 8 s y salida silenciosa con código 0 | Archivo de bloqueo; sin bloqueo | El mutex se libera solo si el proceso muere; un archivo `.lock` queda huérfano |
| D6 | El Extractor lee con `StreamReader` y `FileShare.ReadWrite`, con prefiltro de texto antes de `ConvertFrom-Json` | `Get-Content`; parsear todas las líneas | `Get-Content` carga o es lento en archivos grandes; `ConvertFrom-Json` de PS 5.1 falla en cadenas de más de 2 MB |
| D7 | Parser y escritor RFC 4180 propios en el módulo | `Import-Csv` / `Export-Csv` | `Export-Csv` de PS 5.1 no controla BOM ni CRLF, no distingue vacío de nulo y no da números de línea físicos para `-Verify` |
| D8 | Asociación a tarea por niveles con precedencia fija y marcas Pre/PostTask en `task-marks.jsonl` | Un solo método | Los supuestos sobre STDIN no están verificados; el diseño funciona con cualquiera de ellos |
| D9 | Pruebas con Pester 5 y generadores con semilla propia (100 iteraciones) | Librería PBT externa | No existe una librería PBT mantenida para PowerShell; se documenta como desviación (ver Testing Strategy) |

### Nombres definitivos (los requisitos los marcaban como provisionales)

| Rol | Archivo |
|---|---|
| Extractor | `scripts/Export-KiroCredits.ps1` |
| Remitente | `scripts/Send-KiroCredits.ps1` |
| Resumidor | `scripts/Get-KiroCreditsSummary.ps1` |
| Biblioteca compartida | `scripts/lib/AmxCredits.psm1` |
| Hook de registro | `templates/hooks/post-task-registro-creditos.json` |
| Hook de respaldo | `templates/hooks/agent-stop-registro-creditos.json` |
| Hook opcional de marca de inicio | `templates/hooks/pre-task-marca-inicio.json` |
| Esquema documentado | `docs/credits-schema.md` (versionado en el power) |
| Steering nuevo | `steering/06-registro-creditos.md` |

## Architecture

### Convenciones reutilizadas del power

Revisados `Get-SessionMenu.ps1`, `New-KnowledgeProject.ps1`, `Install-Power.ps1`, `menu.json`, `session-start-sugerencias.json`, `seguimiento-frontmatter.md` y `POWER.md`. Se reutilizan:

- Ayuda basada en comentarios (`.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`) y mensajes en español.
- `[CmdletBinding(SupportsShouldProcess = $true)]` y `-WhatIf` como en `Install-Power.ps1`.
- Escritura con `New-Object System.Text.UTF8Encoding($false)` y `[IO.File]::WriteAllText`, y lectura con `-Encoding UTF8`, como en `New-KnowledgeProject.ps1`.
- Raíz del power con `Split-Path -Parent $PSScriptRoot` (patrón de `Get-SessionMenu.ps1`).
- Hooks `command` con `powershell -NoProfile -ExecutionPolicy Bypass -Command "if (Test-Path ...) {...}; exit 0"` y `timeout: 20`.
- Sincronización de hooks mediante `Sync-Managed` de `New-KnowledgeProject.ps1`.
- `$ErrorActionPreference = 'Stop'` en Export/Send/Summary. `Get-SessionMenu.ps1` conserva `SilentlyContinue` porque es de solo lectura y nunca debe fallar.

### Flujo general

```mermaid
flowchart TD
    A[Disparo: hook PostTask / AgentStop / menú / comando manual] --> B[Export-KiroCredits.ps1]
    B --> C{Carpeta_Datos valida?<br/>fuera de Git, existe Power}
    C -- no --> X1[Exit 2: error grave]
    C -- si --> D[Adquirir Mutex, espera 8 s]
    D -- ocupado --> X0[Exit 0 silencioso]
    D -- ok --> E{Historial existe?}
    E -- si --> F[Verificar integridad: cadena + Manifiesto]
    F -- hallazgos --> X3[Exit 4: Historial alterado, sin escribir]
    F -- ok --> G[Descubrir sesiones]
    E -- no --> G
    G --> H[Por sesion: leer session.json y messages.jsonl en streaming]
    H --> I[Agrupar eventos por turno, elegir ultimo creditSplit]
    I --> J[Asociar tarea: niveles]
    J --> K[Fusionar con Historial por Clave_Turno]
    K --> L[Ordenar, recalcular row_hash, escribir tmp]
    L --> M[Escribir manifest.tmp, reemplazar CSV y Manifiesto]
    M --> N[Escribir summary-quick.json y liberar Mutex]
```

### Secuencia hook a exportación

```mermaid
sequenceDiagram
    participant K as Kiro
    participant H as Hook (powershell -Command)
    participant E as Export-KiroCredits.ps1
    participant M as Mutex Global
    participant S as ~/.kiro/sessions
    participant D as .data/credits
    K->>H: PostTaskExecution (JSON por STDIN)
    H->>H: Test-Path del script instalado
    alt script no existe
        H-->>K: exit 0, sin salida
    else existe
        H->>E: -HookMode -Trigger PostTaskExecution -Mark End
        E->>E: leer STDIN (max 2 s, solo si esta redirigido)
        E->>D: anexar marca de fin a task-marks.jsonl
        E->>M: WaitOne(8 s)
        alt ocupado
            E-->>H: exit 0
        else libre
            E->>D: verificar integridad
            E->>S: leer sesiones (FileShare.ReadWrite)
            E->>D: credits.csv + manifest.json (atomico)
            E->>M: Release
            E-->>H: exit 0 (o 1 si error grave)
        end
        H-->>K: exit code, stdout vacio
    end
```

### Archivos del power y de la carpeta de datos

```text
amx-core-dev-standard/                      (repositorio y power instalado)
  scripts/
    Export-KiroCredits.ps1                  NUEVO
    Send-KiroCredits.ps1                    NUEVO
    Get-KiroCreditsSummary.ps1              NUEVO
    lib/AmxCredits.psm1                     NUEVO
    Get-SessionMenu.ps1                     MODIFICADO (linea de creditos)
    New-KnowledgeProject.ps1                MODIFICADO (sincroniza 2 o 3 hooks)
  templates/hooks/  post-task-registro-creditos.json, agent-stop-registro-creditos.json,
                    pre-task-marca-inicio.json                      NUEVOS
  templates/menu.json, templates/seguimiento-frontmatter.md         MODIFICADOS
  steering/03, 04, 02 MODIFICADOS; steering/06-registro-creditos.md NUEVO
  docs/credits-schema.md                    NUEVO
  tests/credits/*.Tests.ps1 + fixtures      NUEVOS (no se copian al power instalado)
  Install-Power.ps1, POWER.md, README.md    MODIFICADOS

<Power_Instalado>/.data/credits/            (oculta, atributo Hidden, no versionada)
  .gitignore            contenido: *
  credits.csv           Historial
  manifest.json         Manifiesto
  integrity.log         resellos aceptados (-Reseal)
  audit.log             retags y migraciones
  task-marks.jsonl      marcas de inicio y fin de tarea
  sent-state.json       estado del Remitente (separado del Historial)
  state/scan-state.json cache incremental (se puede borrar)
  summary-quick.json    totales para el menu (derivado, se puede borrar)
  summary-latest.md     salida del Resumidor
  diagnostics/          volcados de -DumpHookInput
  backup/               copias .bak de migraciones
```

### Decisión D1: módulo compartido

`AmxCredits.psm1` exporta funciones sin efectos secundarios en disco, salvo las de escritura atómica. Los scripts hacen `Import-Module (Join-Path $PSScriptRoot 'lib\AmxCredits.psm1') -Force`. Funciones principales:

| Grupo | Funciones |
|---|---|
| Rutas y seguridad | `ConvertTo-CanonicalPath`, `Test-PathWithin`, `Test-SafeId`, `Get-ShortId` |
| Descubrimiento | `Get-KiroSessionInfo`, `Select-SessionsForWorkspace` |
| Lectura JSONL | `Read-JsonlStream`, `ConvertFrom-JsonLineSafe` |
| Turnos | `Build-TurnRecords`, `Select-LastCreditSplit`, `Resolve-TaskLink` |
| CSV | `ConvertTo-CsvText`, `ConvertFrom-CsvText`, `Protect-CsvCell`, `Unprotect-CsvCell` |
| Integridad | `Get-RowHash`, `Set-HistoryChain`, `Test-HistoryIntegrity`, `New-Manifest` |
| Historial | `Merge-History`, `Write-HistoryAtomic`, `Import-History` |
| Resumen | `Get-CreditAggregates` |

Alternativas descartadas: dot-sourcing (contamina el ámbito del script y dificulta mockear en Pester), y un módulo instalado en `$env:PSModulePath` (requiere instalación adicional y no está bajo el control del instalador del power).

### Invocación desde hooks y menú

- Hooks: `Export-KiroCredits.ps1 -HookMode -Trigger <nombre>` (ver Hooks).
- Menú: la opción de créditos del `menu.json` instruye al agente a ejecutar `Export-KiroCredits.ps1 -WhatIf`, mostrar el resumen previsto, pedir confirmación y entonces ejecutar sin `-WhatIf` y `Get-KiroCreditsSummary.ps1` (Req. 20.3).
- Manual: `powershell -File <power>\scripts\Export-KiroCredits.ps1 [-AllWorkspaces] [-Verify] [-Reseal]`.

## Components and Interfaces

### Export-KiroCredits.ps1

| Parámetro | Tipo | Descripción |
|---|---|---|
| `-WorkspacePath` | `string[]` | Raíces del workspace. Por defecto el directorio actual. Si el directorio actual es `*-knowledge` y existe `*.code-workspace` en su directorio padre, se leen sus carpetas como raíces |
| `-AllWorkspaces` | switch | Req. 1.7. Incluye todas las carpetas y `_global`; imprime que se amplió el alcance |
| `-SessionsRoot` | `string` | Solo para pruebas. Sustituye a `%USERPROFILE%\.kiro\sessions` y emite advertencia |
| `-IncludePromptText` | switch | Req. 6.4 y 6.5 |
| `-EstimateToolCredits` | switch | Req. 7.4 |
| `-Anonymize` | switch | Req. 11 |
| `-TaskId`, `-SpecName`, `-SinceUtc` | `string` | Etiqueta manual `exacta` (Req. 8.5). Se aplica a turnos nuevos o provisionales con `timestamp >= SinceUtc` |
| `-Retag` | switch | Permite que `-TaskId` también reescriba filas `final`. Se registra en `audit.log` |
| `-UpdateTaskIndex`, `-TaskFile` | switch, `string` | Req. 15.3 y 15.5 |
| `-Verify` | switch | Req. 21.4. Solo lectura del Historial; no lee sesiones |
| `-Reseal` | switch | Req. 21.8 y 21.9 |
| `-HookMode`, `-Trigger` | switch, `string` | Modo para hooks: silencioso, nunca bloquea (ver Error Handling) |
| `-Mark` | `Start` o `End` | Anexa una marca a `task-marks.jsonl` |
| `-DumpHookInput` | `None`, `Structure`, `Raw` | Diagnóstico de supuestos abiertos |
| `-Quiet` | switch | Solo errores |
| `-WhatIf` | switch | Muestra cambios previstos sin escribir (Req. 17.8) |

Códigos de salida:

| Código | Significado |
|---|---|
| 0 | Éxito, sin trabajo, o mutex ocupado |
| 1 | Error inesperado (en `-HookMode` se convierte en 0) |
| 2 | Carpeta_Datos dentro de Git, o Power_Instalado ausente sin `AMX_CREDITS_DATA_DIR` |
| 3 | Historial ilegible o `schema_version` mayor que el conocido |
| 4 | Historial alterado (verificación previa, `-Verify`, o manifiesto ausente sin `-Reseal`) |

### Descubrimiento de sesiones

1. Directorio base: `%USERPROFILE%\.kiro\sessions`, canonicalizado con `[IO.Path]::GetFullPath`.
2. Se enumeran `sessions\<hash>\sess_*` (incluida `_global`) y, si existe, `sessions\cli\sess_*` (Req. 1.10). `origen` = `cli` si proviene de `cli`, `ide` en otro caso, `desconocido` si no se puede determinar.
3. Cada carpeta de sesión se valida: el nombre debe cumplir `^sess_[A-Za-z0-9-]+$`, la ruta canónica debe estar dentro del directorio base (`Test-PathWithin`, comparando con separador final para evitar `sessions-evil`), y no debe ser un punto de reparse (junction o symlink); si lo es se omite con advertencia.
4. Las raíces se leen de `session.json` (`workspacePaths` y `rootPaths`). Si ambos faltan, se usa `.index\index.json` de la carpeta hash como respaldo; su estructura no está verificada, por lo que solo se consulta en ese caso (Req. 1.3). El nombre de la carpeta hash nunca se usa para decidir.
5. Normalización de una raíz: `GetFullPath`, `/` a `\`, sin barra final, minúsculas invariantes. Dos rutas son iguales si sus formas normalizadas son iguales.
6. Una sesión se incluye si la intersección entre sus raíces y las del workspace indicado no es vacía (Req. 1.2 y 1.8). Las sesiones `_global` se omiten salvo `-AllWorkspaces` (Req. 1.9).
7. Identificadores del workspace de la fila: `workspace_root_ids` = lista de `Get-ShortId(raíz)` separados por `|`; `workspace_id` = id de la **primera** raíz de `workspacePaths`; `workspace_name` = nombre de carpeta de esa raíz sin el sufijo `-knowledge`. Alternativa descartada: id del conjunto completo de raíces (cambia al añadir una carpeta y fragmentaría las agregaciones por proyecto).

`Get-ShortId` = primeros 16 caracteres hexadecimales de SHA-256 de la ruta normalizada en UTF-8.

### Lectura de `messages.jsonl`

- Apertura: `New-Object IO.FileStream($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)` y `StreamReader` con UTF-8. Reintenta 3 veces con 500 ms ante `IOException` (Req. 5.4).
- No usa `Get-Content`. Memoria proporcional a una línea más el estado del turno.
- Cada línea pasa por un prefiltro de cadena (`.Contains`) con los marcadores `usage_summary`, `creditSplit`, `"user"`, `turn_start`, `turn_end` y `tool_call`. Las demás líneas incrementan el contador de ignoradas sin parsear.
- Las líneas de más de 1.000.000 de caracteres no se parsean (límite de `ConvertFrom-Json` en PS 5.1). Si son del tipo de interés se registra la bandera `linea_omitida_tamano`. Para `tool_call` se aplica solo una expresión regular sobre el texto crudo para detectar rutas `tasks.md`.
- Una línea no válida que **no** es la última produce una advertencia con `session_id` y número de línea (Req. 2.6). Si es la última del archivo se ignora sin contarla (Req. 5.2).
- El texto de los eventos nunca se interpola en comandos ni en expresiones (Req. 18.4): solo se leen campos con nombre.

### Agrupación por turno

Un recorrido por sesión mantiene `lastUser` (hash, longitud, etiqueta, generación y, en memoria, el texto para inferir tareas), `turnStartTs[turnId]`, `toolCallSpecs[turnId]`, y `creditSplit[executionId]` con el valor de mayor `timestamp` (empate: el posterior en el archivo, Req. 3.1 y 3.2).

Al final del archivo se emite un `TurnRecord` por cada `usage_summary` válido:

- `credits` = `promptTurnSummaries[0].usage`; unidad distinta de `credit` → se conserva el valor, se guarda `credit_unit` y se añade la bandera `unidad_no_credit`.
- `timestamp` = `timestamp` del evento en ISO-8601 UTC; `elapsed_ms`, `status`, `request_count` = número de `requestIds`.
- Prompt = último evento `user` anterior (en orden de archivo) al `turn_start` del mismo `turnId`; si no hay `turn_start`, el último `user` anterior al `usage_summary`, con la bandera `turno_sin_turn_start`. Sin `user` asociable: columnas vacías y bandera `sin_prompt`.
- `used_tools` de `promptTurnSummaries[0].usedTools` si existe; si no, vacío y bandera `sin_usedTools`.
- Los créditos por rol son los del último `creditSplit` del `executionId`. Con más de un turno en el `executionId`, `credit_split_scope = execution`; sin `creditSplit`, vacío y `ausente` con bandera `sin_creditSplit`. Con un solo turno en el `executionId`, el valor `execution` se mantiene igualmente (igual a nivel de turno) para que el Resumidor deduplique siempre por `execution_id`.
- `turn_end` ausente con `usage_summary` presente genera la bandera `turno_incompleto`. Un turno sin `usage_summary` no genera fila (Req. 5.5).

Supuesto no verificado: los tipos `turn_start` y `turn_end` y el campo `turnId` en ellos se tomaron de la descripción del usuario; el código los trata como opcionales (ver Riesgos).

### Banderas de calidad (`source_schema_flags`, separadas por `|`)

`sin_creditSplit`, `sin_usedTools`, `sin_modelId`, `sin_prompt`, `turno_incompleto`, `turno_sin_turn_start`, `unidad_no_credit`, `linea_omitida_tamano`, `tool_estimate`.

### Estado de la fila (`row_state`) y política de actualización

Decisión D2/D3. Se evaluaron dos estrategias:

| Criterio | Reescritura atómica con resello (elegida) | Append-only con filas de corrección |
|---|---|---|
| Cadena de hashes | Se recalcula toda en memoria; es barato para decenas de miles de filas | Se mantiene intacta |
| Req. 9.2, 9.3, 9.5 (una fila por clave) | Se cumple directamente | Se viola; todo consumidor debe deduplicar |
| Envío REST e idempotencia | Una fila por clave | Varias versiones por clave |
| Detección de manipulación | Verificación previa a cada escritura; solo el Extractor reescribe | Más fuerte frente a reescrituras |
| Complejidad | Media | Alta en lectura y en el Resumidor |

Se elige la reescritura atómica porque los requisitos 9.3, 9.5 y 13.7 exigen una fila por `Clave_Turno`. Para limitar el cambio de filas ya selladas:

- Una fila nace `provisional` si su sesión no está cerrada y el `executionId` es el último de la sesión, o si `lastModifiedAt` de la sesión es menor a 24 horas. Pasa a `final` cuando la sesión está cerrada, aparece un `executionId` posterior en la misma sesión, o `lastModifiedAt` supera las 24 horas.
- Solo las filas `provisional` se actualizan, y solo en las columnas mutables: `credits`, `credit_unit`, `elapsed_ms`, `status`, `request_count`, `credits_main`, `credits_delegated`, `credits_auxiliary`, `credit_split_scope`, `title`, `model_id`, `session_last_modified_at`, `used_tools`, `used_tools_count`, `tool_credit_estimate`, columnas de tarea, `source_schema_flags` y `row_state`. Las columnas de identidad, fechas de creación y prompt son inmutables.
- Una fila `final` se congela. Solo `-Retag` puede cambiar las columnas de tarea de una fila final; queda registrado en `audit.log`.
- Una asociación de tarea solo se reemplaza por otra de mayor nivel (`exacta` > `inferida` > `desconocida`).
- Tras cambiar filas, la cadena se recalcula completa y el Manifiesto se resella. Esto es legítimo porque el Extractor verifica la integridad **antes** de escribir (Req. 21.7).

### Asociación a tarea de spec

Algoritmo `Resolve-TaskLink`, aplicado en este orden (el primero que aporta `spec_task_id` gana para el identificador; `spec_name` se toma del primer nivel que lo aporte):

| Nivel | Evidencia | `task_link_confidence` | `task_link_source` |
|---|---|---|---|
| 1 | `-TaskId` / `-SpecName` manual | `exacta` | `manual` |
| 2 | STDIN del hook con identificador de tarea o ruta de `tasks.md` (si se verifica; ver Plan de verificación) | `exacta` | `hook_stdin` |
| 3 | Turno dentro de una ventana de `task-marks.jsonl` con `task_id` | `inferida` | `ventana_tiempo` |
| 4 | `tool_call` sobre `.kiro/specs/<spec>/tasks.md` en el turno (solo aporta `spec_name`) | `inferida` | `tool_call_tasks_md` |
| 5 | Prompt con orden de ejecución de tarea y número `N` o `N.M` (evaluado en memoria) | `inferida` | `prompt` |
| 6 | Sin evidencia | `desconocida` | vacío |

Regla de seguridad del diseño: `exacta` solo puede provenir de los niveles 1 y 2 (Req. 8.8). El patrón del nivel 5 es `(?i)(task|tarea)\s*[:#]?\s*(\d+(\.\d+)*)` aplicado solo si el prompt contiene un verbo de ejecución (`execute`, `start`, `run`, `ejecuta`, `inicia`); el texto del prompt se descarta tras la evaluación cuando no hay `-IncludePromptText` (Req. 8.7). `specWorkflow` de `session.json` se copia a `spec_workflow` aunque no haya tarea.

Formato de `task-marks.jsonl` (una línea JSON por marca, anexado con `FileShare.Read`, UTF-8 sin BOM, no entra en la cadena de hashes):

```json
{"v":1,"event":"start","ts":"2026-11-17T15:04:05Z","trigger":"PreTaskExecution","workspace_id":"3f9a1c0b7d2e4a55","spec_name":"kiro-credit-tracking","task_id":"2.1","id_source":"hook_stdin"}
{"v":1,"event":"end","ts":"2026-11-17T15:09:41Z","trigger":"PostTaskExecution","workspace_id":"3f9a1c0b7d2e4a55","spec_name":"kiro-credit-tracking","task_id":"2.1","id_source":"hook_stdin"}
```

`spec_name` y `task_id` van vacíos cuando el hook no los entrega. Una ventana es el intervalo entre un `start` y el siguiente `end` del mismo `workspace_id`; si falta el `end`, se cierra en el siguiente `start` o a las 4 horas. A la ventana se le suma un margen de 60 s al final porque el `usage_summary` puede escribirse después del hook (pregunta abierta 4). Si hay ventanas solapadas gana la de inicio más reciente. Una ventana sin `task_id` no aporta nivel 3 (solo sirve para análisis futuro).

### Resumidor (`Get-KiroCreditsSummary.ps1`)

Parámetros: `-Since`, `-Until` (UTC), `-Top` (por defecto 10), `-Format Text|Markdown|Both`, `-DataDir`. Lee el CSV con `ConvertFrom-CsvText`, comprueba el Manifiesto y, si no coincide, avisa y continúa (Req. 21.12). Si no hay Historial informa "sin datos" y termina con 0 (Req. 13.10).

Cálculos (todos con `[decimal]` y `InvariantCulture`):

| Métrica | Agrupación | Notas |
|---|---|---|
| Créditos, turnos, `elapsed_ms`, promedio por turno | turno, prompt (`prompt_sha256` con el primer `title`), sesión, día UTC, proyecto (`workspace_id`), `model_id`, `agent_mode` | La suma de cada agrupación es igual al total (partición); filas sin valor de agrupación van al grupo `(sin dato)` |
| Roles | `credits_main`, `credits_delegated`, `credits_auxiliary` | Una fila por `execution_id` con `credit_split_scope` distinto de `ausente`; se informa cuántas filas se excluyeron |
| Tools | frecuencia y créditos por tool | **Atribución por presencia**: el turno completo se atribuye a cada tool presente; no es aditivo ni es una medición |
| Estimación por tool | suma de `tool_credit_estimate` | **Estimación** equitativa; solo existe si se usó `-EstimateToolCredits` |
| Tareas | créditos por `spec_task_id` agrupados por `task_link_confidence` | `inferida` no es lo mismo que `exacta` |
| Top consumidores | turnos y prompts con más créditos | |
| Valores atípicos | turnos con créditos > mediana + 3 × MAD escalada (1,4826 × MAD) | Método robusto; con menos de 10 turnos no se calcula |
| Eficiencia (soporte futuro) | créditos por solicitud (`request_count`), créditos por segundo, prompts repetidos (mismo `prompt_sha256` en más de un turno), proporción de turnos con `status` distinto de éxito | Datos de entrada para el servicio de recomendaciones |

Salida: tabla en texto y `summary-latest.md` en la Carpeta_Datos. Cada sección con valores estimados lleva la etiqueta "ESTIMACIÓN" o "ATRIBUCIÓN POR PRESENCIA".

### Send-KiroCredits.ps1 (contrato **provisional**: el servicio aún no existe)

Parámetros: `-Full`, `-BatchSize` (500), `-IncludeProvisional`, `-AllowPromptText`, `-AllowUnverified`, `-Confirm:$false`, `-WhatIf`, `-DataDir`.

Contrato propuesto:

| Elemento | Valor |
|---|---|
| Método y URL | `POST` a `AMX_CREDITS_ENDPOINT` (URL completa, `https` obligatorio) |
| Autenticación | `Authorization: Bearer <AMX_CREDITS_TOKEN>`. Ninguna variable se escribe en archivos ni logs |
| Cuerpo | `text/csv; charset=utf-8`: encabezado más hasta `BatchSize` filas, con CRLF |
| Cabeceras | `X-Schema-Version`, `X-Batch-Id` y `Idempotency-Key` (mismo valor), `X-Row-Count` |
| `Idempotency-Key` | SHA-256 de las `Clave_Turno` y los `fields_hash` ordenados del lote; el mismo lote reenviado repite la clave |
| Éxito | 200, 201, 202, 204 y 409 (lote ya recibido) |
| No reintentable | 400, 401, 403, 404, 422: se informa código y mensaje (sin token) y se detiene |
| Reintentable | 408, 429, 5xx, tiempo agotado (30 s): hasta 4 reintentos con espera 1, 2, 4 y 8 s más jitter de ±20 %; se respeta `Retry-After` |
| 413 | Se divide el lote a la mitad y se reintenta |
| Redirecciones | `-MaximumRedirection 0`; una respuesta 3xx se trata como error (Req. 18.6) |
| TLS | En PS 5.1 se fuerza `[Net.SecurityProtocolType]::Tls12` |

Flujo: validar variables y esquema `https` → `Verify` del Historial (si hay hallazgos, se niega salvo `-AllowUnverified`, Req. 12.15) → negarse si alguna fila tiene `prompt_text` y no hay `-AllowPromptText` → seleccionar filas → mostrar confirmación (filas, rango de fechas, endpoint sin token, presencia de `prompt_text`) → enviar por lotes → registrar en `sent-state.json` solo lo confirmado con 2xx.

`sent-state.json` (separado del Historial): `{ "v": 1, "sent": { "<session>|<execution>|<turn>": "<fields_hash>" }, "last_success_utc": "..." }`. `fields_hash` es SHA-256 de los campos de la fila sin `row_hash`; se calcula al enviar porque `row_hash` cambia cuando una fila anterior se actualiza (cadena). Una fila se envía si su clave no está en el estado o si su `fields_hash` cambió. Por defecto solo se envían filas `final`; `-IncludeProvisional` incluye las demás. Esto precisa el criterio 12.13 ("filas posteriores al último envío exitoso") para soportar filas que cambian de estado. `-Full` ignora el estado. Los registros del script contienen solo conteos, códigos y rangos de fechas (Req. 12.12).

### Hooks

JSON v1, mismo formato que `session-start-sugerencias.json`. Rutas con `\\` escapadas en JSON.

`templates/hooks/post-task-registro-creditos.json`:

```json
{
  "version": "v1",
  "hooks": [
    {
      "name": "Registro de créditos al terminar una tarea (AMX)",
      "description": "Registra en el histórico del power el consumo de créditos de Kiro tras cada tarea de spec. Solo lectura de ~/.kiro/sessions, sin costo de modelo, sin salida y sin bloquear. Si el power no está instalado, no hace nada.",
      "trigger": "PostTaskExecution",
      "timeout": 20,
      "action": {
        "type": "command",
        "command": "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \"$s = Join-Path $env:USERPROFILE '.kiro\\powers\\installed\\amx-core-dev-standard\\scripts\\Export-KiroCredits.ps1'; if (Test-Path -LiteralPath $s) { & $s -HookMode -Trigger PostTaskExecution -Mark End; exit $LASTEXITCODE }; exit 0\""
      }
    }
  ]
}
```

`templates/hooks/agent-stop-registro-creditos.json` es idéntico salvo `name` ("Registro de créditos al detenerse el agente (AMX)"), `"trigger": "AgentStop"` y el comando sin `-Mark`: `& $s -HookMode -Trigger AgentStop`.

`templates/hooks/pre-task-marca-inicio.json` (opcional): `"trigger": "PreTaskExecution"`, `"timeout": 10` y `& $s -HookMode -Trigger PreTaskExecution -Mark Start -MarkOnly`, que solo anexa la marca de inicio y no exporta.

Comportamiento del script en `-HookMode`:

- Todo el cuerpo está dentro de `try/catch`. Los códigos 0 y 1 se devuelven como 0; los códigos 2, 3 y 4 se devuelven como 1 con **una** línea en stderr sin rutas de usuario ni contenido de filas (por ejemplo `AMX-CREDITOS: historial alterado; ejecute -Verify`) (Req. 16.5, 16.6).
- stdout permanece vacío si no hay error grave (Req. 16.7). Se suprimen las salidas de éxito, `Write-Host` y `Write-Output`.
- STDIN solo se lee si `[Console]::IsInputRedirected`, con `ReadToEndAsync().Wait(2000)`, para no bloquear cuando Kiro no proporciona entrada.
- Mutex `Global\AmxKiroCredits_<ShortId(DataDir)>`: `WaitOne(8000)`; si falla, sale con 0 y el siguiente disparo recoge el turno (idempotencia, Req. 16.10). Se captura `AbandonedMutexException` como adquirido.
- Presupuesto de 20 s: la espera del mutex es 8 s y la exportación incremental se limita con un cronómetro de 10 s; si se agota, escribe lo ya procesado y termina (el resto se procesa en el siguiente disparo).
- Los hooks solo ejecutan el Extractor; el Remitente nunca se invoca desde un hook (Req. 16.9).

Colocación por el instalador y por `New-KnowledgeProject.ps1`: el instalador copia `templates/hooks/*.json` al power instalado. `New-KnowledgeProject.ps1` los sincroniza con `Sync-Managed` en `{workspace}-knowledge\.kiro\hooks\` (Req. 16.11): los dos obligatorios siempre y `pre-task-marca-inicio.json` solo con `-EnableTaskMarks` (opcional).

### Plan de verificación de supuestos abiertos (`-DumpHookInput`)

`-DumpHookInput Structure` (por defecto cuando se usa el parámetro) escribe `diagnostics\hook-<Trigger>-<yyyyMMddTHHmmssZ>.json` con: disparador, cwd, hora UTC, versión de PowerShell, nombres (no valores) de variables de entorno que empiecen con `KIRO`, y para el STDIN un árbol de claves con tipo y longitud, más el valor truncado a 80 caracteres únicamente para claves cuyo nombre coincida con `(?i)(id|task|spec|path|name|trigger|event)`. `Raw` guarda la entrada completa y avisa que puede contener contenido del proyecto; requiere el parámetro explícito. Los volcados no se envían ni se resumen.

Para la pregunta 4 (¿ya existe el `usage_summary` cuando se dispara el hook?), cada volcado añade `latest_usage_summary_utc` y `latest_event_utc` de la sesión más reciente del workspace, leídos justo al inicio del hook. El procedimiento manual:

1. Instalar con la variable `AMX_CREDITS_DUMP=Structure` o editar temporalmente los hooks para añadir `-DumpHookInput Structure`.
2. Ejecutar una tarea de spec corta.
3. Revisar `diagnostics\`: si `PostTaskExecution` trae `task`/`spec` en STDIN, se promueve el nivel 2 a `exacta`; si el `usage_summary` del turno finalizado no está presente al disparar, queda confirmado que hace falta el siguiente disparo (el diseño ya lo soporta).
4. Registrar el resultado en `{workspace}-knowledge/tests/` y actualizar este diseño.

## Data Models

### Esquema CSV `credits.csv` (`schema_version = 1`)

Codificación UTF-8 sin BOM, separador coma, comillas dobles, CRLF, encabezado en minúsculas con guion bajo, orden fijo (el de esta tabla). Los vacíos se escriben sin comillas; un texto vacío no se distingue de un nulo. Fechas: ISO-8601 UTC con `Z`. Números: punto decimal, sin separador de miles, `InvariantCulture`.

| # | Columna | Tipo | Obligatoria | Descripción |
|---|---|---|---|---|
| 1 | `schema_version` | entero | sí | 1 |
| 2 | `session_id` | texto id | sí | Parte de la Clave_Turno |
| 3 | `execution_id` | texto id | sí | Parte de la Clave_Turno |
| 4 | `turn_id` | texto id | sí | Parte de la Clave_Turno |
| 5 | `timestamp` | fecha UTC | sí | Del evento `usage_summary` |
| 6 | `ingested_at` | fecha UTC | sí | Se fija al crear la fila y no cambia |
| 7 | `workspace_id` | hex16 | sí | Id de la primera raíz |
| 8 | `workspace_name` | texto | sí | Nombre de carpeta, o id anónimo |
| 9 | `root_count` | entero | sí | Número de raíces de la sesión |
| 10 | `workspace_root_ids` | hex16 separados por `\|` | sí | Una por raíz |
| 11 | `user_id` | texto | sí | Usuario o id anónimo |
| 12 | `machine_id` | texto | sí | Equipo o id anónimo |
| 13 | `title` | texto | no | `title` de `session.json` |
| 14 | `origen` | `ide`, `cli`, `desconocido` | sí | |
| 15 | `agent_mode` | texto | no | `vibe` o `spec` |
| 16 | `spec_workflow` | texto | no | |
| 17 | `model_id` | texto | no | Vacío si falta |
| 18 | `session_created_at` | fecha UTC | no | |
| 19 | `session_last_modified_at` | fecha UTC | no | |
| 20 | `credits` | decimal | sí | Sin redondeo |
| 21 | `credit_unit` | texto | sí | `credit` normalmente |
| 22 | `elapsed_ms` | entero | no | |
| 23 | `status` | texto | no | |
| 24 | `request_count` | entero | no | |
| 25 | `credits_main` | decimal | no | |
| 26 | `credits_delegated` | decimal | no | |
| 27 | `credits_auxiliary` | decimal | no | |
| 28 | `credit_split_scope` | `execution` o `ausente` | sí | |
| 29 | `prompt_sha256` | hex64 | no | |
| 30 | `prompt_length` | entero | no | |
| 31 | `user_message_tag` | texto | no | |
| 32 | `peer_prompt_generation` | texto | no | |
| 33 | `prompt_text` | texto | no | Solo con `-IncludePromptText`, 500 caracteres máximo |
| 34 | `used_tools` | nombres separados por `\|` | no | |
| 35 | `used_tools_count` | entero | no | |
| 36 | `tool_credit_estimate` | decimales separados por `\|` | no | **Estimación**, no medición |
| 37 | `spec_name` | texto | no | |
| 38 | `spec_task_id` | texto | no | |
| 39 | `task_link_confidence` | `exacta`, `inferida`, `desconocida` | sí | |
| 40 | `task_link_source` | texto | no | `manual`, `hook_stdin`, `ventana_tiempo`, `tool_call_tasks_md`, `prompt` |
| 41 | `source_schema_flags` | banderas separadas por `\|` | no | |
| 42 | `row_state` | `provisional` o `final` | sí | |
| 43 | `row_hash` | hex64 | sí | Cadena SHA-256 |

Clave única: `Clave_Turno = session_id|execution_id|turn_id`. Los tres valores deben cumplir `^(?!\.+$)[A-Za-z0-9._-]+$`; si no, la fila se omite con advertencia (Req. 18.5). Orden de filas: `timestamp` ascendente y, ante empate, `Clave_Turno` (Req. 9.10). No se escriben rutas absolutas (Req. 11.6). Cambiar, añadir, renombrar o quitar columnas incrementa `schema_version`; la migración añade columnas vacías y crea `backup\credits.csv.v<N>.bak` (Req. 9.9).

### Escape y neutralización de fórmulas

- Escritura: un campo se entrecomilla si contiene coma, comilla, CR o LF; las comillas se duplican (RFC 4180).
- Neutralización (Req. 10.11): en columnas de **texto**, si el valor coincide con `^'*[=+\-@\t\r]` se antepone una comilla simple. Las columnas numéricas y de fecha no se neutralizan porque el escritor controla su formato.
- Lectura: se quita exactamente una comilla inicial cuando el resto coincide con `^'*[=+\-@\t\r]`. La regla es biyectiva: un título literal `'=x` se escribe `''=x` y se recupera igual, lo que garantiza el round trip del Req. 10.10.

### Cadena de hashes y Manifiesto

```text
row_hash[i] = SHA256_hex( UTF8( f1 + 0x1F + f2 + 0x1F + ... + f42 + 0x1E + row_hash[i-1] ) )
row_hash[0] usa cadena vacía como row_hash anterior
```

`f1..f42` son los valores serializados (tras neutralización, antes de entrecomillar) de las columnas 1 a 42, en orden. Así `-Verify` recalcula a partir del CSV leído sin conocer el Extractor.

`manifest.json`:

```json
{
  "manifest_version": 1,
  "schema_version": 1,
  "csv_sha256": "<hex64 del archivo credits.csv>",
  "row_count": 1234,
  "last_row_hash": "<hex64>",
  "sealed_at_utc": "2026-11-17T15:04:05Z",
  "tool_version": "1.0.0"
}
```

Escritura atómica en orden: (1) `credits.csv.tmp`; (2) `manifest.json.tmp`; (3) `File.Replace` del CSV (o `File.Move` si no existe); (4) `File.Replace` del Manifiesto. Si el proceso muere entre (3) y (4), `manifest.json.tmp` queda en disco. En la siguiente ejecución, si `sha256(credits.csv)` coincide con el `csv_sha256` de `manifest.json.tmp` y la cadena es válida, se promueve el temporal en lugar de reportar alteración. Cualquier otro desajuste es un hallazgo.

### `-Verify`, `-Reseal`

- `-Verify` es de solo lectura, no toca el Directorio_Sesiones y corre en el mutex. Hallazgos con número de línea física del CSV: `fila_alterada` (hash recalculado ≠ almacenado), `cadena_rota` (el hash de una fila no encadena con la anterior: filas eliminadas, insertadas o reordenadas), `encabezado_invalido`, `manifiesto_ausente`, `manifiesto_sha256`, `manifiesto_filas`, `manifiesto_ultimo_hash`. Salida con código 4 si hay al menos un hallazgo.
- Una fila alterada y su sucesora producen hallazgos distintos: la primera como `fila_alterada` y las siguientes no se reportan como cadena rota si su propio hash coincide con el recalculado usando el hash almacenado de la anterior. Con este criterio de **encadenamiento local** (se recalcula cada fila usando el `row_hash` almacenado de la anterior), una alteración puntual produce un único hallazgo y una eliminación produce uno en la fila que sigue.
- `-Reseal` acepta el CSV actual: valida el encabezado y que todas las filas sean parseables, recalcula la cadena y el Manifiesto, y anexa a `integrity.log` `fecha`, número de hallazgos aceptados y usuario de Windows. También es el camino cuando el CSV existe sin Manifiesto (Req. 21.9).
- Limitación documentada (Req. 21.1 y 14.7): quien recalcule la cadena completa y el Manifiesto no es detectado; ocultar la carpeta es disuasorio, no una barrera.

### Estado auxiliar

`state/scan-state.json`: `{ "v":1, "sessions": { "<session_id>": { "size": 123, "mtime_utc": "...", "all_final": true } } }`. Una sesión con `size` y `mtime` sin cambios y `all_final` se omite. Es una caché: borrarla no cambia el resultado, solo el tiempo. Alternativa descartada: reanudar la lectura desde un desplazamiento en bytes (el último `creditSplit` y el último `user` exigen el contexto previo).

`summary-quick.json`: `{ "generated_utc": "...", "workspace_id": "...", "last7d_credits": 12.5, "by_session": { "<session_id>": 3.2 } }` para las líneas del menú; se escribe tras cada exportación exitosa.

### Modelo de datos

```mermaid
erDiagram
    SESSION_JSON ||--o{ TURN_ROW : "origina"
    MESSAGES_JSONL ||--o{ TURN_ROW : "usage_summary"
    TURN_ROW ||--|| MANIFEST : "sellado por"
    TURN_ROW }o--o| TASK_WINDOW : "ventana_tiempo"
    TURN_ROW ||--o| SENT_STATE : "fields_hash enviado"
    TURN_ROW {
        string session_id PK
        string execution_id PK
        string turn_id PK
        datetime timestamp
        decimal credits
        string row_state
        string task_link_confidence
        string row_hash
    }
    MANIFEST {
        string csv_sha256
        int row_count
        string last_row_hash
        datetime sealed_at_utc
    }
    TASK_WINDOW {
        datetime start_ts
        datetime end_ts
        string spec_name
        string task_id
    }
    SENT_STATE {
        string turn_key PK
        string fields_hash
    }
```

### Seguridad y privacidad

| Medida | Diseño |
|---|---|
| Rutas | Toda ruta se canonicaliza y se valida con `Test-PathWithin` contra tres bases: Directorio_Sesiones (lectura), raíces del workspace (lectura de `tasks.md` solo si se requiere) y Carpeta_Datos/directorio de sal/Proyecto_Conocimiento (escritura). Se rechazan `..`, puntos de reparse y prefijos de nombre parecido |
| Datos no ejecutables | Los valores de los logs nunca se pasan a `Invoke-Expression`, `& `, `Start-Process`, ni se interpolan en rutas; los ids se validan antes de usarse como clave |
| CSV | Neutralización de fórmulas (ver arriba) |
| Prompt | Solo `prompt_sha256`, `prompt_length`, etiqueta y generación; `prompt_text` solo con `-IncludePromptText` (500 caracteres) y con advertencia. `assistant`, `tool_call`, `tool_result` nunca salen |
| `title` | Se guarda y se envía (decisión del usuario); no se registra en la consola |
| Anonimización | `SHA256(sal + valor)` en hex de 16 caracteres, sal de 32 bytes aleatorios en `%USERPROFILE%\.kiro\amx-credit-tracking\salt`; mismo valor → mismo id. También sustituye `workspace_name`. Las filas ya escritas conservan su `user_id` (solo se aplica a filas nuevas) |
| Secretos | `AMX_CREDITS_ENDPOINT` y `AMX_CREDITS_TOKEN` solo en variables de entorno; ni plantillas ni logs los contienen; `Send` enmascara cualquier cadena `Bearer ...` en mensajes de error |
| Red | Solo `https`, TLS 1.2, sin redirecciones, confirmación previa, bloqueo si hay `prompt_text` o Historial no verificado |
| Git | La Carpeta_Datos no puede estar dentro de un repositorio (busca `.git` en la carpeta y ancestros, siempre, también con `-WhatIf`); el Extractor nunca ejecuta `git` |
| Ocultación | Prefijo `.` y atributo Hidden son disuasorios; la detección es el hash encadenado y el Manifiesto |
| Análisis | `amx-security-dev-standard` puede ejecutarse sobre `scripts/` (Gitleaks, Semgrep) antes de publicar |

### Instalador (`Install-Power.ps1`)

Cambios (sin implementar en esta fase):

1. **Copia correcta de carpetas.** `Copy-Item -Recurse` sobre un destino existente crea `scripts\scripts` en reinstalaciones. Se cambia a crear el destino y copiar su contenido (`Copy-Item -Path "$src\*" -Destination $dest -Recurse -Force`) para `steering`, `scripts`, `templates` y `assets`. Se excluye siempre `.data` y `tests`.
2. **Nunca borrar `.data\`.** No se usa espejo (`robocopy /MIR`) en el Power_Instalado. Antes de copiar se cuenta `(Get-ChildItem .data -Recurse -File).Count`; al terminar se compara y se informa (Req. 22.2 y 22.3).
3. **Crear `.data\credits\`** si falta, con `[IO.File]::SetAttributes(... Hidden)` sobre `.data` y un `.gitignore` con `*`.
4. **Verificar los hooks.** Se leen `templates/hooks/*.json`, se extraen los nombres `*.ps1` referenciados con la expresión `[A-Za-z0-9-]+\.ps1` y se comprueba que existan en `<Power_Instalado>\scripts\`; los que falten se listan con advertencia (Req. 22.4).
5. **Incluir `lib\` y los hooks nuevos** en la verificación.
6. Soporta `-WhatIf` (ya usa `ShouldProcess`).

**Hook existente de `Get-SessionMenu.ps1` (corrección documentada, no implementada).** El hook `session-start-sugerencias.json` apunta a `<Power_Instalado>\scripts\Get-SessionMenu.ps1`, pero la carpeta instalada contiene hoy solo `POWER.md` y `steering/` (registrada como `user-added` desde el repositorio), así que el `Test-Path` falla y el hook no hace nada. La causa raíz es que no se ejecutó la copia del instalador, o Kiro la limpió. Las correcciones: el cambio 1 (copia de `scripts/`), la verificación del cambio 4 y, como red de seguridad, la sección de Riesgos sobre la persistencia de `.data\`.

### Integración con steering, menú y documentación

| Archivo | Cambio |
|---|---|
| `steering/03-seguimiento-tareas.md` | Describe el campo opcional `creditos` del frontmatter y la columna "Créditos" opcional de `INDEX.md` (Req. 15.1) |
| `templates/seguimiento-frontmatter.md` | Añade `# creditos: 0   # opcional, créditos acumulados de la tarea (los actualiza Export-KiroCredits -UpdateTaskIndex)` comentado (Req. 15.6) |
| `steering/04-inicio-de-sesion.md` | Referencia al registro de créditos y a la línea de resumen del menú (Req. 20.1) |
| `steering/02-bootstrap-knowledge.md` | Menciona que `New-KnowledgeProject.ps1` sincroniza los hooks y que el Historial vive en la Carpeta_Datos del power (Req. 20.4) |
| `steering/06-registro-creditos.md` | Nuevo: uso, advertencias (`creditSplit`, estimación, ocultar ≠ proteger) y supuestos |
| `templates/menu.json` | Nuevo ítem `creditos`, grupo `base`, condición `siempre`; la acción ejecuta `Export -WhatIf`, muestra el resumen y pide confirmación (Req. 20.2 y 20.3) |
| `scripts/Get-SessionMenu.ps1` | Si existe `summary-quick.json`, imprime una línea con los créditos de los últimos 7 días y los de la sesión más reciente con consumo; si no existe, la omite sin error (Req. 15.7 y 15.8) |
| `scripts/New-KnowledgeProject.ps1` | Sincroniza los hooks de créditos con `Sync-Managed` |
| `POWER.md`, `README.md` | Registran scripts, steering e hook nuevos (Req. 17.7), el onboarding sigue sin bloquearse (Req. 20.5) |

`-UpdateTaskIndex`: solo con el parámetro explícito y `-TaskFile` dentro de `{workspace}-knowledge`, el Extractor suma los créditos de las filas que coinciden por `-TaskId`, `-SpecName` o rango `-SinceUtc`/`-Until`, escribe `creditos:` en el frontmatter del archivo y agrega o actualiza la columna "Créditos" **al final** del `INDEX.md` (añadiendo celdas vacías a las demás filas). `Get-SessionMenu.ps1` lee solo las celdas 0 a 3, por lo que la columna final no lo afecta. El criterio "por rama de trabajo" del Req. 15.3 no puede cumplirse con las columnas actuales (el CSV no guarda rama) y se sustituye por `-TaskId`, `-SpecName` o rango de fechas (ver puntos para el usuario).

### Compatibilidad PowerShell 5.1

- Sin `??`, `?.`, ternario, `&&`, `||`, `-AsHashtable`, `ForEach-Object -Parallel`, `Get-Content -AsByteStream`, ni `ConvertFrom-Json -Depth`. Se usa `if`/`else`.
- JSON: `ConvertFrom-Json` con prefiltro; las líneas sobre 1.000.000 de caracteres no se parsean. `ConvertTo-Json -Depth 10` donde se serializa (como `Install-Power.ps1`).
- Números: `[decimal]::Parse($s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture)`; los `double` del JSON se convierten con `ToString('R', InvariantCulture)`. Fechas con `[DateTime]::ParseExact`/`ToString('yyyy-MM-ddTHH:mm:ssZ', Invariant)` en UTC.
- Entrada y salida: `StreamReader`/`StreamWriter` con `UTF8Encoding($false)`; `[Console]::OutputEncoding` UTF-8 como en `Get-SessionMenu.ps1`.
- `Set-StrictMode -Version 2`. Arreglos de un elemento forzados con `@()`.
- Windows primero: separadores `\`, atributo Hidden con `[IO.File]::SetAttributes`, mutex `Global\`. PowerShell 7 en otros sistemas no está en alcance de v1.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system-essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: Round trip del CSV con escape y neutralización

*For any* conjunto de Registros_Turno cuyos campos de texto contengan comas, comillas, CR, LF, Unicode y valores que empiecen con `=`, `+`, `-`, `@`, tabulador o comilla simple seguida de esos caracteres, escribir el CSV_Historial y volver a leerlo produce Registros_Turno equivalentes, y ningún campo de texto serializado empieza (tras desentrecomillar) con un carácter de fórmula.

**Validates: Requirements 10.9, 10.10, 10.11**

### Property 2: Formato invariante a la cultura

*For any* Registro_Turno con créditos decimales y fechas, y *for any* cultura regional activa, la serialización usa punto decimal sin separador de miles, fechas ISO-8601 UTC con `Z`, codificación UTF-8 sin BOM y fin de línea CRLF.

**Validates: Requirements 2.7, 10.1, 10.4, 10.5, 17.6**

### Property 3: Conservación de créditos

*For any* conjunto de sesiones sintéticas válidas, la suma de `credits` del Historial es igual a la suma de `usage` de los eventos `usage_summary` válidos de las sesiones seleccionadas, sin redondeo.

**Validates: Requirements 2.1, 2.7**

### Property 4: Historial canónico e idempotente

*For any* conjunto de sesiones y *for any* N ≥ 1, ejecutar el Extractor N veces seguidas sin cambios en las sesiones produce un Historial idéntico al de la primera ejecución; además el número de filas es igual al de Claves_Turno distintas y las filas están ordenadas por `timestamp` y Clave_Turno.

**Validates: Requirements 9.2, 9.3, 9.4, 9.5, 9.10**

### Property 5: Conservación ante desaparición de sesiones

*For any* Historial construido a partir de un conjunto de sesiones, eliminar cualquier subconjunto de esas sesiones y volver a ejecutar el Extractor conserva todas las filas del Historial sin modificar sus columnas.

**Validates: Requirements 9.6, 9.11**

### Property 6: Equivalencia incremental ante sesiones en curso

*For any* `messages.jsonl` válido y *for any* prefijo del archivo (incluso uno que termina en una línea incompleta), procesar el prefijo y luego el archivo completo produce el mismo Historial que procesar solo el archivo completo.

**Validates: Requirements 5.2, 5.5, 16.10**

### Property 7: Último creditSplit por executionId

*For any* secuencia de eventos `creditSplit` de un `executionId` en cualquier orden de archivo, el valor asignado a los Registros_Turno es el del evento con mayor `timestamp` y, ante empate, el que aparece más tarde en el archivo.

**Validates: Requirements 3.1, 3.2, 3.3**

### Property 8: Tolerancia al ruido

*For any* sesión válida y *for any* inserción de líneas no JSON, eventos de tipo desconocido, eventos `usage_summary` sin `usage` o campos opcionales ausentes, los Registros_Turno de los eventos válidos son los mismos que sin ruido y el proceso termina sin error.

**Validates: Requirements 2.5, 2.6, 4.1, 4.2, 5.2**

### Property 9: Filtro de workspace

*For any* conjunto de sesiones con una o varias raíces y *for any* raíz objetivo escrita con mayúsculas, minúsculas y tipo de barra arbitrarios, el Extractor selecciona exactamente las sesiones cuyas raíces intersectan la raíz objetivo; las sesiones `_global` se incluyen solo con `-AllWorkspaces`.

**Validates: Requirements 1.2, 1.7, 1.8, 1.9**

### Property 10: Contención de rutas e identificadores

*For any* ruta candidata (con `..`, mayúsculas, barras mixtas, prefijos de nombre parecidos o puntos de reparse) y *for any* identificador, `Test-PathWithin` acepta solo rutas dentro de las bases permitidas, y `Test-SafeId` acepta solo identificadores con caracteres alfanuméricos, guion, guion bajo y punto que no sean solo puntos.

**Validates: Requirements 1.5, 1.4, 18.2, 18.5**

### Property 11: Privacidad del contenido por defecto

*For any* sesión con prompts, respuestas del asistente y llamadas a tools con contenido aleatorio marcado, ningún archivo ni salida de consola generados por el Extractor con parámetros por defecto contiene esos contenidos; con `-IncludePromptText`, `prompt_text` tiene como máximo 500 caracteres y es un prefijo del prompt original.

**Validates: Requirements 6.2, 6.3, 6.4, 6.7, 18.3**

### Property 12: Estimación por tool

*For any* Turno con al menos una tool y créditos no negativos, con `-EstimateToolCredits` la suma de `tool_credit_estimate` es igual a `credits` dentro de 1e-9, el número de valores es igual a `used_tools_count`, y sin el parámetro la columna queda vacía.

**Validates: Requirements 7.1, 7.4, 7.5, 7.7**

### Property 13: Asociación a tarea y confianza

*For any* combinación de evidencias (parámetro manual, STDIN del hook, ventana de tiempo, tool_call sobre `tasks.md`, prompt, ninguna), `Resolve-TaskLink` elige la fuente de mayor precedencia, asigna `task_link_confidence = exacta` solo cuando la fuente es `manual` o `hook_stdin`, y deja `desconocida` con campos vacíos si no hay evidencia.

**Validates: Requirements 8.3, 8.4, 8.5, 8.6, 8.8, 8.9**

### Property 14: Cadena de hashes sin alteración

*For any* Historial generado por el Extractor sin modificaciones externas, `-Verify` reporta cero hallazgos y termina con código 0.

**Validates: Requirements 21.2, 21.3, 21.10**

### Property 15: Detección de alteración

*For any* Historial con al menos dos filas y *for any* modificación externa única (alterar un campo, eliminar una fila, insertar una fila, intercambiar dos filas, truncar el final, borrar el Manifiesto), `-Verify` reporta al menos un hallazgo con su número de línea y termina con código distinto de 0.

**Validates: Requirements 21.5, 21.6, 21.9, 21.11**

### Property 16: Anonimización determinista

*For any* valor de usuario o equipo y *for any* sal, derivar el Identificador_Anonimo dos veces produce el mismo resultado, y con `-Anonymize` ninguna columna del CSV contiene el nombre de usuario ni el de equipo reales.

**Validates: Requirements 11.1, 11.4, 11.5**

### Property 17: Partición de las agregaciones

*For any* conjunto de filas y *for any* agrupación entre turno, prompt, sesión, día, proyecto, modelo y modo, la suma de créditos de los grupos es igual a la suma de créditos de todas las filas, y las sumas por rol cuentan cada `execution_id` una sola vez.

**Validates: Requirements 13.1, 13.3, 13.7, 13.8**

### Property 18: Filtro por rango de fechas del Resumidor

*For any* conjunto de filas y *for any* rango `-Since`/`-Until`, las métricas calculadas incluyen exactamente las filas con `timestamp` dentro del rango.

**Validates: Requirements 13.6**

### Property 19: Estado de envío del Remitente

*For any* secuencia de respuestas del servicio simulado (2xx, 4xx, 5xx, tiempo agotado) por lote, solo las filas de lotes con respuesta exitosa quedan marcadas en `sent-state.json`, y una ejecución posterior sin cambios envía cero filas.

**Validates: Requirements 12.10, 12.11, 12.13**

## Error Handling

| Situación | Comportamiento | Código |
|---|---|---|
| Carpeta_Datos dentro de un repositorio Git (también con `-WhatIf`) | Mensaje con ruta y repositorio, sin escribir | 2 |
| Power_Instalado ausente y sin `AMX_CREDITS_DATA_DIR` | Indica ejecutar `Install-Power.ps1` o definir la variable | 2 |
| Historial ilegible o `schema_version` mayor | Detención sin modificar | 3 |
| Verificación previa con hallazgos, o CSV sin Manifiesto sin `-Reseal` | Detención sin modificar; indica `-Verify` o `-Reseal` | 4 |
| Línea JSON inválida (no última) | Advertencia con `session_id` y número de línea; continúa | 0 |
| Última línea incompleta | Se ignora sin contarla | 0 |
| `usage_summary` sin `promptTurnSummaries` o `usage` | Se omite con advertencia | 0 |
| Unidad distinta de `credit` | Se conserva el valor, bandera y advertencia | 0 |
| `messages.jsonl` bloqueado | 3 reintentos de 500 ms; luego advertencia y siguiente sesión | 0 |
| Id con caracteres no permitidos | Fila omitida con advertencia | 0 |
| Ruta fuera de las bases permitidas o punto de reparse | Se omite con la ruta rechazada | 0 |
| Mutex ocupado más de 8 s | Sale en silencio | 0 |
| Interrupción durante la escritura | Quedan `*.tmp`; el CSV definitivo no se trunca; la siguiente ejecución promueve el Manifiesto temporal si corresponde | 0 |
| Cualquier excepción en `-HookMode` | Se atrapa; 0, salvo error grave (2, 3, 4) que devuelve 1 con una línea en stderr | 0 o 1 |
| Remitente sin variable, sin `https` o con 3xx | Mensaje con el nombre de la variable o el motivo, sin enviar | 1 |
| Remitente con 4xx/5xx/tiempo agotado | Código y mensaje sin token; no marca filas | 1 |

Principios: los errores por sesión no abortan el proceso (Req. 17.4); los mensajes y registros nunca incluyen rutas de usuario completas en `-HookMode`, contenido de filas, prompts ni tokens; con `$ErrorActionPreference = 'Stop'` cada sesión se procesa dentro de su propio `try/catch`.

## Testing Strategy

### Enfoque dual

- **Pruebas unitarias y de ejemplo**: formato de bytes del CSV, JSON de las plantillas de hook, parámetros y códigos de salida, comportamientos de `-WhatIf`, rechazo dentro de un repositorio Git, `-Verify` con manifiesto ausente, recreación de la Carpeta_Datos, migración de esquema con `.bak`, instalador sobre una carpeta temporal dos veces, menú sin Historial.
- **Pruebas de propiedades**: las 19 propiedades anteriores.

### Herramientas

- **Pester 5** como dependencia de desarrollo (Windows 10 trae Pester 3.4; se requiere `Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser`). Se ejecuta en Windows PowerShell 5.1 y en PowerShell 7.
- **Propiedades**: no existe una librería de pruebas de propiedades mantenida para PowerShell. Para respetar la regla de no reimplementar una librería, se adopta la mínima capa viable: generadores de entradas con `System.Random` y semilla fija registrada en la salida, ejecutados con `-ForEach` de Pester por semilla (mínimo 100 iteraciones por propiedad). No hay reducción automática de contraejemplos; se imprime la semilla para reproducir. Se deja como punto de decisión del usuario (alternativa: FsCheck vía .NET, que añade una dependencia binaria).
- Etiqueta de cada prueba de propiedad: `# Feature: kiro-credit-tracking, Property N: <texto>`.
- Cada propiedad se implementa con **una** prueba de propiedades.

### Fixtures

- Un generador `tests/credits/fixtures/New-SyntheticSession.ps1` crea sesiones en `$TestDrive` (no datos reales). Cubre: con `creditSplit` y `usedTools`; antigua sin ambos; última línea incompleta; línea inválida; varios `creditSplit` por `executionId`; multi-raíz; `_global`; sin `modelId`; bajo `cli`; línea de más de 1 MB; contenido aleatorio con marcadores únicos para la propiedad de privacidad.
- Pruebas con `-SessionsRoot` apuntando al `$TestDrive`; las del Remitente usan un servicio simulado (`Mock Invoke-WebRequest`) y nunca la red.
- Pruebas del instalador: `-KiroHome` apuntando a un directorio temporal.

### Cobertura de los criterios no cubiertos por propiedades

| Criterios | Tipo de prueba |
|---|---|
| 1.6, 5.1, 5.3, 5.4 | Ejemplo: hash de los archivos fuente antes y después; archivo abierto por otro proceso |
| 9.7, 9.8, 9.9 | Ejemplo con interrupción simulada, versión mayor y migración |
| 12.1 a 12.9, 12.12, 12.14, 12.15, 18.6 | Ejemplos con el servicio simulado |
| 14.1 a 14.10, 22.* | Ejemplos e integración con carpetas temporales |
| 15.*, 20.* | Ejemplos: `menu.json`, frontmatter, `INDEX.md` sin otras filas modificadas |
| 16.1 a 16.9 | Smoke: JSON válido, comando no-op sin script, códigos de salida, stdout vacío |
| 17.1 a 17.5 | Smoke en 5.1 y 7; búsqueda estática de operadores no soportados |
| 12.6, 18.1 | Smoke: búsqueda de secretos con Gitleaks o patrón en los archivos del power |
| 3.6, 7.6, 10.7, 14.7, 18.8, 21.1, 22.7 | Smoke de existencia y contenido mínimo en `docs/credits-schema.md` y steering |

### Verificación manual de supuestos abiertos

1. STDIN de los hooks y orden de escritura del `usage_summary` con `-DumpHookInput` (ver Plan de verificación).
2. Nombre exacto de los triggers aceptados por Kiro (ver Riesgos).
3. Existencia y estructura de `sessions\cli` si se usa Kiro CLI.
4. Persistencia de `.data\` tras actualizar el power: instalar, crear un archivo centinela en `.data\`, actualizar y reinstalar desde Kiro, comprobar.
5. `main + delegated + auxiliary` frente a la suma de `usage` por `executionId` en sesiones reales.

Cada ejecución manual deja un documento QA en `{workspace}-knowledge/tests/` con su fila en `tests/INDEX.md` (Req. 19.6). Por la Regla 12.4 no se prueba interfaz ni navegador.

## Riesgos y supuestos abiertos remanentes

| # | Riesgo o supuesto | Mitigación |
|---|---|---|
| R1 | **Nombre del trigger.** Los requisitos usan `PostTaskExecution` y `PreTaskExecution` (documentación de Kiro). Las herramientas internas que crean hooks listan `PostTaskExec` y `PreTaskExec` | Verificar con el selector de hooks de Kiro al instalar; si difiere, solo cambia el campo `trigger` de las plantillas |
| R2 | El esquema de `messages.jsonl` no está documentado; `turn_start`, `turn_end` y `turnId` en ellos son supuestos | Parseo tolerante, banderas `turno_sin_turn_start` y `turno_incompleto`; pruebas con fixtures sin esos eventos |
| R3 | `.data\` podría borrarse al actualizar el power | Req. 22: reconstrucción, `AMX_CREDITS_DATA_DIR` fuera del power y verificación manual 4 |
| R4 | El hook puede dispararse antes de escribirse el `usage_summary` | Idempotencia, margen de 60 s en ventanas, disparo `AgentStop` de respaldo |
| R5 | Atribución a tarea inferida puede ser errónea | Nunca se marca `exacta` sin evidencia determinista; el Resumidor separa por confianza |
| R6 | `creditSplit` es acumulativo por `executionId` y su interpretación no está confirmada | `credit_split_scope`, deduplicación por `execution_id`, documentación (Req. 3.6) |
| R7 | Hash sin clave: quien recalcule toda la cadena no es detectado | Documentado; HMAC con la sal local posible en `schema_version = 2` |
| R8 | La línea "sesión actual" del menú es 0 al iniciar la sesión | Se muestra la sesión más reciente con consumo |
| R9 | Líneas de más de 1 MB no se parsean en PS 5.1 | Bandera `linea_omitida_tamano`; el texto de usuario grande no afecta a los créditos |
| R10 | `-UpdateTaskIndex` agrega una columna al `INDEX.md`; `New-KnowledgeProject.ps1` genera filas con 5 columnas | Probar que la sincronización del índice tolera la columna adicional antes de habilitarlo |
| R11 | Rendimiento si el CSV supera ~100.000 filas | Reescritura completa sigue siendo lineal; si se supera, introducir archivos mensuales en `schema_version = 2` |
| R12 | Contrato REST provisional | Todo en `Send-KiroCredits.ps1` y `docs/credits-schema.md`; se ajusta al definirse el OpenAPI |
