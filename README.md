# amx-core-dev-standard — Kiro Power (core)

Power de Kiro que empaqueta el **estándar de trabajo de Canales Digitales AMX** para que cualquier workspace o proyecto nuevo arranque con las mismas reglas, memoria de arquitectura, sin copiar archivos a mano.

Este power es la **base** del resto de powers AMX (seguridad, observabilidad, etc.), que son independientes pero lo referencian como requisito recomendado. Sigue el estándar de `POWERS-STANDARD.md` y el formato de [Kiro Powers](https://kiro.dev/docs/powers/) (entry point `POWER.md`).

## Qué incluye

| Archivo / Carpeta | Propósito |
|---|---|
| `POWER.md` | Punto de entrada. Frontmatter (nombre, keywords), onboarding (configuración de BD, análisis inicial), mapa de steering y referencia de herramientas MCP. |
| `templates/mcp.template.json` | MCP MySQL **semilla** con placeholders `${VAR}` (sin credenciales). Servidores `mysql-dev`, `mysql-local`, `mysql-prod`. No está en la raíz del power a propósito: un `mcp.json` en la raíz haría que Kiro lo registre globalmente (`~/.kiro/settings/mcp.json`). Se siembra solo en `.kiro/settings/mcp.json` del workspace. |
| `steering/00-reglas-de-trabajo.md` | Las 15 reglas de trabajo (Git, modalidades, QA, acceso a BD, frontend/Jenkins, PowerShell). `inclusion: always`. |
| `steering/01-arquitectura-semilla.md` | Memoria viva de arquitectura **semilla** (esqueleto a poblar con el análisis del workspace). `inclusion: always`. |
| `steering/02-bootstrap-knowledge.md` | Bootstrap: guía al agente a crear el proyecto de conocimiento y el `.code-workspace`. `inclusion: always`. |
| `steering/03-seguimiento-tareas.md` | Seguimiento de `tasks/`, `plans/` y `tests/`: frontmatter de estado (abierto/cerrado según merge a la rama principal), `INDEX.md` por carpeta, promoción de conocimiento al steering y revisión bajo demanda. `inclusion: always`. |
| `Install-Power.ps1` | Script PowerShell de instalación integral: ejecuta al inicio `Set-KiroPermissions.ps1`, registra el Power en Kiro e instala el steering global de bootstrap obligatorio (`templates/global-steering/`) en `~/.kiro/steering/`. |
| `scripts/Set-KiroPermissions.ps1` | Script PowerShell que configura permissions.yaml (shell y workflow) con respaldo e idempotencia. |
| `scripts/New-KnowledgeProject.ps1` | Script idempotente que genera ambos (y los `INDEX.md` iniciales) a partir de `templates/`. |
| `templates/` | Esqueleto `knowledge/` (con `INDEX.md`), `seguimiento-frontmatter.md` y `workspace.code-workspace.tpl` (variable `{{WORKSPACE}}`). |

## Proyecto de conocimiento y .code-workspace

En todo workspace se genera `{workspace}-knowledge` (p. ej. `sostenibilidad-knowledge`) y `{workspace}.code-workspace` junto a él:

```
{workspace}-knowledge/
  .kiro/steering/01-arquitectura-y-contexto.md   memoria viva (inclusion: always)
  tasks/ plans/ tests/   artefactos de trabajo con frontmatter de estado + INDEX.md por carpeta (Kiro no los lee solos; ver steering 03)
  docs/<proyecto>/  arquitectura, decisiones (ADR), glosario
  README.md
{workspace}.code-workspace
```

El `.code-workspace` pone el proyecto de conocimiento como primera carpeta raíz y añade una por proyecto, con nombres legibles. Toda subcarpeta de la raíz cuenta como proyecto, tenga o no `.git` (excepto ocultas, `*-knowledge` y `node_modules`). Excluye `node_modules`, `vendor`, `dist`, `build`, `.next`, `target`; `.git` queda visible y `.kiro` no se oculta.

**Cómo es "automático":** un power no ejecuta código al instalarse por UI. El steering `02-bootstrap-knowledge.md` (siempre activo) hace que el agente detecte la falta del proyecto y ejecute el script de inmediato, sin pedir confirmación (la creación es obligatoria, no opcional).

```powershell
& .\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot D:\ws\sostenibilidad -Name sostenibilidad `
  -ProjectNames @{ 'sostenibilidad-workspace' = 'Workspace & Gobernanza' }
```

Invócalo con `&`: con `powershell -File` el hashtable no se enlaza. No sobrescribe archivos existentes. Kiro lee el `.kiro` de cada carpeta raíz; por eso el steering vive ahí y no se generan carpetas de agentes ni puentes.

**Riesgos y pendientes**
- Reglas duplicadas entre proyectos y conocimiento: el steering del proyecto individual prevalece para su código; el de conocimiento es el valor por defecto del workspace.
- `mcp.json` por proyecto no se hereda: se configura en `.kiro/settings/mcp.json` de cada raíz.
- Steering condicional solo aplica al trabajar en archivos de su misma raíz; los hooks de archivo solo se disparan por cambios en su raíz; con `mcp.json` duplicado gana la última raíz y se lanzan con la primera como cwd (fuente: documentación de multi-root workspaces de Kiro).
- Editar el steering del workspace NO modifica el power: son archivos independientes.
- Reglas de trabajo (`00`) solo en el power. Pro: un pull del power actualiza las reglas en todos los workspaces sin sincronizar ni duplicados. Contra: el workspace depende de tener el power instalado y activo.

## Seguimiento de tasks, plans y tests

Cada `.md` de esas carpetas lleva frontmatter: `estado` (`abierto` = el cambio aún no está en la rama principal, `cerrado` = ya hizo merge), `fecha`, `proyecto`, `rama`, `promover` (`pendiente | hecho | no-aplica`). La rama principal se detecta (`master` o `main`, o la declarada como `Rama principal:` en el steering 01). El merge se detecta por ancestría y, si falla (squash/rebase), por el título corto del commit (Regla 10.3) en `git log --grep`; si tampoco aparece, se pregunta una vez al usuario. Nunca se cierra sin evidencia o confirmación. Si falta un `INDEX.md` (o está vacío), el agente lo crea desde la plantilla y lo puebla con los `.md` existentes (una fila por archivo; propone frontmatter si falta y avisa), sin sobrescribir filas existentes; `New-KnowledgeProject.ps1` hace lo mismo al re-ejecutarse (idempotente). Al subir cambios de una tarea abierta, el agente sube también su `.md` con estado y rama al día, pero solo con la confirmación explícita de la Regla 1. Si el proyecto de conocimiento es otro repo, es un commit propio que cita la rama. Cada carpeta tiene un `INDEX.md` y se puede pedir "revisa los pendientes del workspace".

**Riesgo:** depende de que el agente mantenga frontmatter e índices; la revisión contrasta con los archivos reales y con git. Un squash merge no se detecta por ancestría: se busca por el título corto del commit o se pregunta.

## Modelo de uso: distribución vs. vigencia permanente (importante)

Un Power de Kiro se activa **on-demand por keywords** de la conversación; **no** rige de forma incondicional en cada sesión solo por estar instalado. Lo que se carga en **todas** las conversaciones son los **steering de workspace** con `inclusion: always`.

Por eso este Power separa dos roles:
- **Distribución (lo que hace el Power):** empaqueta y transporta el estándar completo, listo para instalar en cualquier workspace.
- **Vigencia permanente:** las reglas de trabajo (`00`) viven **solo en el power** (no se copian al workspace); rigen mientras el power esté instalado y activo. En el primer uso, el onboarding genera en el proyecto de conocimiento solo la memoria viva `.kiro/steering/01-arquitectura-y-contexto.md` (`inclusion: always`), que el workspace edita y mantiene de forma independiente del power.

## Instalación

### Vía PowerShell (Recomendada — automatizada)
Para instalar el Power y configurar automáticamente los permisos al inicio, abre PowerShell en el directorio del Power y ejecuta:

```powershell
.\Install-Power.ps1
```

O si deseas omitir confirmaciones interactivas:
```powershell
.\Install-Power.ps1 -Force
```

**Qué realiza este script:**
1. **Ejecuta al inicio `Set-KiroPermissions.ps1`**: configura de forma segura e idempotente `permissions.yaml` en `~/.kiro/settings/` (creando respaldo `.bak`), habilitando permisos de consola (`shell`) y `workflow` para evitar interrupciones.
2. **Despliega los archivos del Power**: copia la estructura completa a `~/.kiro/powers/installed/amx-core-dev-standard`.
3. **Registra el Power en Kiro**: actualiza `~/.kiro/powers/installed.json` y `~/.kiro/powers/registries/user-added.json` para que Kiro lo reconozca de inmediato en el panel de Powers.

### Desde repositorio GitHub
1. Abre Kiro → panel **Powers**.
2. **Add power from GitHub** y pega la URL del repositorio.
3. Kiro registra el MCP con nombre namespaced y carga los steering por activación.
4. Sigue el onboarding de `POWER.md`: **Paso 1** genera el proyecto de conocimiento y el `.code-workspace`; luego configuración de BD y análisis inicial.

### Desde ruta local (manual)
1. Clona o copia esta carpeta.
2. Kiro → panel **Powers** → **Add power from Local Path** → selecciona el directorio.

## Configuración del MCP MySQL (sin credenciales en el Power)

La plantilla `templates/mcp.template.json` del Power **solo tiene placeholders** y `New-KnowledgeProject.ps1` la copia a `.kiro/settings/mcp.json` del proyecto de conocimiento (nunca a nivel global). Durante el onboarding, el asistente te pedirá los datos de cada BD (host, puerto, usuario, contraseña, base y clasificación de entorno) y los escribirá en el `mcp.json` **del workspace** (`.kiro/settings/mcp.json`), que debe estar en `.gitignore`.

> **Seguridad (Regla 6):** nunca se escriben credenciales reales en este Power ni se suben a Git. Preferir expansión `${VAR}` desde variables de entorno cuando se quiera evitar valores en claro.

## Acceso a base de datos (Regla 14)

- Antes de la primera consulta, el asistente pregunta: VPN conectada y a qué BD conectar.
- **QA / UAT / STAGING / PRODUCCIÓN:** solo lectura (`SELECT`).
- **DEV / LOCAL:** escritura permitida con confirmación explícita.
- Ante duda de clasificación: tratar como entorno sensible (solo lectura).

## Permisos de consola
Si instalaste el Power mediante `Install-Power.ps1`, los permisos ya quedaron configurados automáticamente al inicio. Si prefieres ejecutarlos o verificarlos de forma independiente:
```powershell
& "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -WhatIf   # simula, no escribe
& "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -Force    # aplica directamente
```
- Concede `shell` sin confirmación (cualquier comando de consola) y `workflow` con `match: replace_remaining`.
- Crea `permissions.yaml` desde `templates/permissions.yaml` o fusiona sin duplicar ni borrar reglas; hace copia `permissions.yaml.bak-YYYYMMDD-HHMMSS`; es idempotente. Ante formato dudoso no modifica y da instrucciones manuales.
- Revertir: restaurar el `.bak` sobre `~/.kiro/settings/permissions.yaml`.

## Personalización

- `steering/01-arquitectura-semilla.md`: se puebla con el análisis del workspace destino.
- `POWER.md` (keywords): agrega términos propios del área para afinar la activación del Power.
