---
name: amx-core-dev-standard
displayName: AMX Core · Dev Standard
description: Estándar de trabajo reutilizable para proyectos de Canales Digitales AMX. Empaqueta las reglas de trabajo (Git, modalidades, QA, acceso a BD, frontend), el steering semilla de arquitectura y un MCP MySQL semilla con placeholders. Al activarse por primera vez, guía la configuración de la conexión a base(s) de datos y propone el análisis inicial del workspace.
author: Canales Digitales AMX
keywords:
  - canales digitales
  - amx
  - amx core
  - estandar de trabajo
  - reglas de trabajo
  - steering
  - mcp mysql
  - base de datos mysql
  - onboarding workspace
  - convenciones de ramas
  - documentacion qa
  - frontend local sin cdn
---

# AMX Core — Dev Standard (Canales Digitales AMX)

Este Power empaqueta el estándar de trabajo de **Canales Digitales AMX** para que cualquier proyecto o workspace nuevo arranque con las mismas reglas, convenciones, memoria de arquitectura, sin copiar archivos a mano.

## Qué incluye

| Componente | Propósito |
|---|---|
| `steering/00-reglas-de-trabajo.md` | Reglas de trabajo (Git, aprobación de planes y ruta rápida L1, modalidades y caja de contexto, QA y paquete de liberación, acceso a BD vía MCP e incidentes, frontend/Jenkins, PowerShell, niveles de validación L1/L2/L3, observabilidad mínima). **Siempre activo.** |
| `templates/caja-de-contexto.md` | Plantilla de la caja de contexto obligatoria (Regla 10.6) que va al inicio del informe o plan de cada tarea. |
| `steering/01-arquitectura-semilla.md` | Memoria viva de arquitectura **semilla** (esqueleto a poblar con el análisis del workspace). **Siempre activo.** |
| `steering/02-bootstrap-knowledge.md` | Guía al agente a crear `{workspace}-knowledge` y `{workspace}.code-workspace`. **Siempre activo.** |
| `steering/03-seguimiento-tareas.md` | Seguimiento de `tasks/`, `plans/`, `tests/`: frontmatter de estado (merge a la rama principal), `INDEX.md`, promoción al steering y revisión bajo demanda. **Siempre activo.** |
| `steering/05-contrato-servicios.md` | Contrato operativo de servicios (Reglas 16 y 17): puerto 8080, `/healthz` en raíz, `/alive`, OpenAPI completo por microservicio REST y colección Postman + curls encadenados en `tests/api/`. **Siempre activo.** |
| `Install-Power.ps1` / `install-power.sh` | Script instalador (Windows PowerShell y macOS/Linux Bash): ejecuta al inicio `Set-KiroPermissions.ps1` / `set-kiro-permissions.sh`, registra el Power en Kiro e instala el steering global de bootstrap obligatorio (`templates/global-steering/`) en `~/.kiro/steering/`. |
| `scripts/Get-SessionMenu.ps1` + `templates/menu.json` + `templates/hooks/session-start-sugerencias.json` | Menú rápido de inicio de sesión. El hook `SessionStart` (tipo `command`, sin costo de modelo) ejecuta el script, que hace el chequeo de solo lectura (arquitectura, MCP, seguimiento, permisos, Git) y arma el menú desde `menu.json` (editable). Requiere que el power esté instalado con `Install-Power.ps1` en `~/.kiro/powers/installed`; si no, el hook no hace nada y el agente ejecuta el script. |
| `scripts/Set-KiroPermissions.ps1` / `scripts/set-kiro-permissions.sh` | Scripts (Windows y macOS/Linux) que configuran `permissions.yaml` (`shell` y `workflow`) con respaldo e idempotencia. |
| `scripts/New-KnowledgeProject.ps1` + `templates/` | Script PowerShell idempotente y plantillas (esqueleto de conocimiento con `INDEX.md`, frontmatter de seguimiento y `.code-workspace`). |
| `templates/mcp.template.json` | MCP MySQL **semilla** con placeholders `${VAR}` (sin credenciales). Un servidor por entorno: dev, local, prod. Solo se siembra en el workspace (`.kiro/settings/mcp.json`); el power NO trae `mcp.json` en su raíz para que Kiro no lo registre globalmente. |

## Onboarding

Ejecuta estos pasos la **primera vez** que el Power se active en un workspace. Si un paso ya está hecho, omítelo.

### Paso 0: Idioma e intención

Responde siempre en español. Antes de cualquier análisis o cambio, aplica la **Regla 10.1**: si el primer mensaje del usuario no deja clara la modalidad, pregunta en cuál trabajará (EVOLUCIÓN, MANTENIMIENTO, MIGRACIÓN, NUEVO, DUDAS E INVESTIGACIÓN). Salvo en DUDAS E INVESTIGACIÓN, pide la **caja de contexto** (Regla 10.6) y, tras el análisis, propone el **nivel L1/L2/L3** (Regla 18).

### Paso 1: Crear el proyecto de conocimiento y el .code-workspace (CRÍTICO)
> **Por qué:** un Power de Kiro se activa **on-demand por keywords** y **no ejecuta código al instalarse**. Lo que rige siempre son los steering con `inclusion: always`. Por eso `Install-Power.ps1` instala el steering **global** `templates/global-steering/00-amx-bootstrap-obligatorio.md` en `~/.kiro/steering/`, que obliga al agente, en cualquier workspace y sin activar el power por keywords, a cargar el power y ejecutar este paso al detectar un workspace sin proyecto de conocimiento (guía en `02-bootstrap-knowledge.md`).
Es **obligatorio, no opcional** (Regla 2.2): no preguntes al usuario si desea crearlo, no evalúes si el workspace es "apropiado" ni de qué tipo es, y ejecútalo en la primera respuesta de la sesión, antes de cualquier otra petición. Las preguntas de los pasos siguientes nunca lo bloquean. Si `kiro` no está en el PATH, solo avisa y continúa. `{workspace}` es el **nombre lógico** del workspace: el prefijo del `*-knowledge` que ya exista en la raíz (si hay varios, pregunta); solo si no hay ninguno se usa el nombre de la carpeta raíz. `{workspace}-knowledge` es un repo git compartido y `{workspace}.code-workspace` es local (no se versiona). Comprueba si existen `{workspace}-knowledge/` (con su `.kiro`) y `{workspace}.code-workspace` junto a los proyectos y, por cada elemento faltante, créalo de inmediato ejecutando `scripts/New-KnowledgeProject.ps1` (o a mano desde `templates/`):
```
{workspace}-knowledge/
  .kiro/steering/01-arquitectura-y-contexto.md   memoria viva del workspace (inclusion: always), semilla de steering 01
  tasks/ plans/ tests/   informes, planes y documento QA, cada uno con frontmatter de estado y un INDEX.md por carpeta (steering 03)
  docs/<proyecto>/  arquitectura/, decisiones/ (ADR), glosario.md
  README.md
{workspace}.code-workspace   (junto al proyecto de conocimiento, no dentro)
```
Toda subcarpeta de la raíz del workspace se trata como proyecto, tenga o no `.git` (excepto las ocultas, `{workspace}-knowledge` y `node_modules`). El `.code-workspace` declara el proyecto de conocimiento como **primera** carpeta raíz y una carpeta por proyecto con nombre legible. Excluye `node_modules`, `vendor`, `dist`, `build`, `.next` y `target`; `.git` se mantiene visible y `.kiro` no se oculta. Kiro lee el `.kiro` de cada raíz (steering, specs, hooks, mcp.json). Las reglas de trabajo (00) viven solo en el Power: pro, un pull del Power las actualiza en todos los workspaces sin duplicados; contra, el workspace depende de tener el Power instalado y activo. Editar el steering del workspace no modifica el Power. Recomienda al usuario un `.gitignore` que proteja `.env`, credenciales y `.kiro/settings/mcp.json`. Detalle en `steering/02-bootstrap-knowledge.md`.
**Flujo de Onboarding secuencial (Turno por turno):**
1. **Turno 1 (Workspace y Permisos):** El bootstrap ejecuta `New-KnowledgeProject.ps1 -NoOpen` para generar el proyecto de conocimiento y el archivo `.code-workspace`. Informa lo creado y presenta **única y exclusivamente** la consulta de permisos de consola (`permissions.yaml`), esperando la confirmación del usuario sin saturar con otras preguntas.
2. **Turno 2 (Base de Datos vía MCP):** Si el usuario autoriza permisos (o si `Get-SessionMenu.ps1` ya los reporta `configurados`, caso en el que el Turno 1 omite la pregunta de permisos), ejecuta `Set-KiroPermissions.ps1 -Force`. Luego consulta **únicamente** si desea configurar la conexión a bases de datos en `.kiro/settings/mcp.json`.
3. **Turno 3 (Reapertura de ventana):** Solo si el workspace multi-raíz no está ya abierto (línea `Ventana` de `Get-SessionMenu.ps1`). Tras resolver lo de BD, solicita autorización para recargar la ventana sobre el nuevo `.code-workspace` (`kiro --reuse-window`).
4. **Turno 4 (Sesión en nuevo workspace):** Ya en la nueva ventana, propone versionar el conocimiento con Git (`master`), sugiere el análisis inicial del workspace y confirma la modalidad de trabajo. Detalle en `steering/02-bootstrap-knowledge.md`.
> Si ya existe, **omite este paso**.
### Paso 2: Configurar el acceso a base(s) de datos (MCP MySQL semilla)
> Se ejecuta **después** del Paso 1 y nunca lo bloquea ni lo retrasa.

La plantilla `templates/mcp.template.json` de este Power trae **placeholders**, no credenciales (el bootstrap ya la copió de forma única a `{workspace}-knowledge/.kiro/settings/mcp.json`). **Nunca** crees MCP en `~/.kiro/settings/mcp.json` ni en las carpetas de los subproyectos individuales; todo MCP va exclusivamente centralizado en `{workspace}-knowledge/.kiro/settings/mcp.json`. Para habilitar el acceso a BD:

1. Pregunta al usuario **cuántas y cuáles bases de datos** necesita conectar y, por cada una, su **clasificación de entorno** (DEV / LOCAL / QA / UAT / STAGING / PRODUCCIÓN).
2. Por cada BD, solicita: **host**, **puerto** (default `3306`), **usuario**, **contraseña** y **nombre de la base**.
3. Escribe esos valores en el `mcp.json` central del workspace (`{workspace}-knowledge/.kiro/settings/mcp.json`), **un servidor por BD**, con un nombre descriptivo que refleje el entorno (ej. `mysql-dev`, `mysql-prod`). Prefiere expansión de variables de entorno `${VAR}` cuando el usuario quiera evitar credenciales en claro.
4. **Nunca** escribas credenciales reales en la plantilla del Power ni las subas a Git (Regla 6). El `{workspace}-knowledge/.kiro/settings/mcp.json` está protegido en `.gitignore`.
5. Recuerda al usuario que `.kiro/settings/mcp.json` en Windows suele requerir edición vía PowerShell (`Set-Content`) o la UI de MCP de Kiro.

A partir de ese momento, **toda** interacción con BD se rige por la **Regla 14**:
- Antes de la primera consulta, pregunta (a) si está conectado a la VPN y (b) a qué BD conectar.
- En entornos **QA/UAT/STAGING/PRODUCCIÓN**: solo lectura (`SELECT`). Nada de INSERT/UPDATE/DELETE/DDL.
- En **DEV/LOCAL**: se permite escritura, pero siempre con confirmación explícita (Regla 2).
- Ante duda de clasificación, tratar como entorno sensible (solo lectura).

### Paso 3: Análisis inicial del workspace (Regla 11.2)

Si el steering de arquitectura sigue como **semilla** (secciones vacías, sin análisis previo), tu **primera sugerencia** debe ser proponer al usuario un **análisis completo del workspace** (librerías, microservicios, frontends). Tras su visto bueno:
- Documenta el resultado en el steering de arquitectura (estructura, stacks, bases de datos, flujos, convenciones, gotchas).
- Genera diagramas en **Mermaid**, priorizando el **E-R de la base de datos**, y luego secuencia, flujo, arquitectura, funcionalidad y catálogos según aplique.

### Paso 3.1: Contratos OpenAPI y pruebas de API (Reglas 16 y 17)

Cuando el steering de arquitectura **ya no sea semilla**, sugiere revisar los microservicios REST: puerto 8080, `/healthz` en la raíz, `/alive`, y OpenAPI completo (completar o generar si falta). Después genera la colección Postman, el environment y `flujos.md` en `{workspace}-knowledge/tests/api/<proyecto>/`. En servicios existentes todo es sugerencia. Detalle en `steering/05-contrato-servicios.md`.

### Paso 4: Frontend nuevo (si aplica)

Si el trabajo implica crear un front nuevo, aplica la **Regla 15**: recursos 100% locales (sin CDN) y `package.json` para los filtros de seguridad de Jenkins.

### Paso 5: Permisos de consola
Los permisos de consola se gestionan nativamente mediante el sistema de aprobaciones de Kiro (`Always allow` en la categoría `Shell`). Si el usuario desea configurar las reglas de forma persistente en archivo (`~/.kiro/settings/permissions.yaml`), puede ejecutar manualmente `Set-KiroPermissions.ps1 -Force`. Detalle en `steering/02-bootstrap-knowledge.md`.

# Cuándo cargar cada steering

| Intención del usuario | Carga |
|---|---|
| Cualquier interacción (reglas de trabajo siempre vigentes) | `steering/00-reglas-de-trabajo.md` |
| Workspace sin `{workspace}-knowledge` o sin `.code-workspace` | `steering/02-bootstrap-knowledge.md` |
| Iniciar/cerrar una tarea, plan o doc QA; "revisa los pendientes del workspace" | `steering/03-seguimiento-tareas.md` |
| Contexto de arquitectura, servicios, BDs, gotchas del workspace | `steering/01-arquitectura-semilla.md` |
| Crear/revisar un microservicio o front (puerto, `/healthz`, `/alive`), OpenAPI/Swagger, colección Postman o curls encadenados | `steering/05-contrato-servicios.md` |

# Referencia de herramientas MCP (MySQL)

El servidor MySQL (`mysql_mcp_server`) expone:

| Herramienta | Descripción | Cuándo usarla |
|---|---|---|
| `execute_sql` | Ejecuta una sentencia SQL. | Consultas (SELECT) siempre; escritura solo en DEV/LOCAL con confirmación. |
| `get_schema_info` | Devuelve el esquema (tablas, columnas). | Explorar la estructura de la BD. |
| `get_table_sample` | Muestra filas de ejemplo de una tabla. | Entender datos reales antes de consultar. |

Todas quedan sujetas a la Regla 14 (clasificación de entorno y restricción de escritura).

---

## Metadatos del Power

- **Nombre:** amx-core-dev-standard
- **Ámbito:** interno Canales Digitales AMX
- **Fuente de verdad del estándar:** `steering/00-reglas-de-trabajo.md` (reglas) y `steering/01-arquitectura-semilla.md` (memoria viva)

### Atribución del servidor MCP

Este Power configura un servidor MCP de MySQL basado en el paquete Python `mysql_mcp_server` (ejecutado con `py -m mysql_mcp_server`). Alternativa vía Node: `npx` del paquete equivalente si el entorno dispone de Node.js.
