---
inclusion: always
---
# AMX Core · Estándar obligatorio (steering global)

Este archivo lo instala `Install-Power.ps1` en `~/.kiro/steering/` para que el estándar de Canales Digitales AMX rija en **todos** los workspaces, sin depender de que el power `amx-core-dev-standard` se active por keywords. El estándar **no es opcional**.

## Verificación previa: ¿la carpeta abierta es la raíz del workspace?
Antes del Turno 1, comprueba que la carpeta abierta sea la **carpeta padre** que agrupa los proyectos y no un repo individual. Si en su raíz hay señales de proyecto único (`.git`, `package.json`, `pom.xml`, `build.gradle`, `*.csproj`, `requirements.txt`, `go.mod`) y no existe ningún `*-knowledge/` en ella, **no crees nada**. Pregunta de forma única y exclusiva: *"Esta carpeta parece un proyecto individual. ¿Cuál es la carpeta raíz del workspace (la que contiene todos los proyectos) donde debo crear `{workspace}-knowledge`?"*. Continúa con el Turno 1 solo cuando el usuario confirme la ruta. Si el usuario indica que no desea el estándar en esta carpeta, respétalo y no repitas la pregunta en la sesión.

## Flujo de Onboarding Inicial (Secuencial y guiado, una pregunta a la vez)
Cuando en un workspace falta `{workspace}-knowledge/` o `{workspace}.code-workspace`, se sigue estrictamente este orden secuencial:

### Turno 1: Generación del Workspace + Pregunta ÚNICA sobre Permisos
1. Activa el power `amx-core-dev-standard` (`kiro_powers`, action `activate`) para cargar las reglas de trabajo (`00`), el bootstrap (`02`) y el inicio de sesión (`04`). Responde siempre en español.
2. Determina `{workspace}` (nombre lógico: el prefijo del `*-knowledge` existente en la raíz; si no hay, el nombre de la carpeta raíz). Ejecuta de inmediato:
   ```powershell
   & <ruta-del-power>\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot <raiz> -Name <workspace> -ProjectNames @{ '<carpeta>' = '<Nombre>' } -NoOpen
   ```
   (Ruta del power en `~/.kiro/powers/installed/amx-core-dev-standard`, en `~/.kiro/powers/registries/user-added.json` o en el workspace. El usuario concederá permisos mediante el aviso nativo de Kiro `Your approval is required to continue: Shell`, recomendando `Always allow`).
3. Informa brevemente en el chat lo creado (`{workspace}-knowledge/` y `{workspace}.code-workspace`).
4. **Validación previa de permisos (obligatoria):** ejecuta `Get-SessionMenu.ps1` (o usa el bloque `[AMX-SESSION-MENU` del hook) y lee la línea `Permisos de consola`. Ese script verifica que `~/.kiro/settings/permissions.yaml` ya tenga `shell: allow` y `workflow: allow` (`replace_remaining`).
   - **Si ya están `configurados`:** NO muestres el bloque de permisos ni ofrezcas modificar el archivo. Indica en una línea que los permisos ya están correctos y pasa directo al Turno 2 (pregunta de BD).
   - **Si están `pendientes`:** muestra **única y exclusivamente** el bloque de permisos de consola con la siguiente estructura textual exacta:
   ```markdown
   ### Permisos de consola y ejecución autónoma (Pendiente)
   Actualmente Kiro te solicitará confirmación manual (el botón Allow) en cada comando de PowerShell/Git.

   - **Para qué sirve:** Configurar permissions.yaml con shell: allow permite al asistente trabajar de forma fluida y autónoma sin interrumpirte en cada acción de desarrollo.
   - **Seguridad:** Las operaciones de riesgo (git commit, git push, comandos destructivos y escrituras en base de datos) seguirán requiriendo siempre tu confirmación explícita en el chat.
   - **Acción:** ¿Deseas que ejecute Set-KiroPermissions.ps1 para habilitar la ejecución continua? (Kiro te mostrará el botón Allow para aprobar la ejecución de este script).
   ```
5. **DETENERSE AQUÍ** (solo si mostraste el bloque de permisos). Queda estrictamente prohibido preguntar por BD, análisis o reapertura en ese turno. Espera la respuesta del usuario.

### Turno 2: Configurar Permisos (si aplica) + Pregunta ÚNICA sobre Base de Datos (MCP)
1. Si en el Turno 1 los permisos ya estaban `configurados`, no hay nada que aplicar. Si estaban pendientes y el usuario responde que sí: ejecuta de inmediato `& <ruta-del-power>\scripts\Set-KiroPermissions.ps1 -Force`. Si responde que no, confirma que se mantendrán las preguntas individuales por comando.
2. A continuación, pasa al **Paso 2: Conexión a Base de Datos (MCP MySQL)**.
   Explica que el workspace cuenta con una plantilla MCP (`.kiro/settings/mcp.json`) con placeholders `${MYSQL_*}` y pregunta **única y exclusivamente**:
   *"¿Deseas configurar la conexión a base(s) de datos ahora (indicando host, puerto, usuario, contraseña, nombre de la base y entorno: DEV/LOCAL/QA/UAT/STAGING/PROD) o prefieres omitirlo por el momento?"*
3. **DETENERSE AQUÍ.** Espera la respuesta del usuario.

### Turno 3: Configurar BD (si aplica) + Solicitud ÚNICA de Reapertura de Ventana (solo si no está ya abierto el workspace)
1. Si el usuario proporcionó datos de BD, escríbelos en `.kiro/settings/mcp.json`. Si prefirió omitirlo, indícalo brevemente.
2. **Validación previa de ventana (obligatoria):** si la ventana ya está abierta sobre el `.code-workspace` (la línea `Ventana` del bloque `[AMX-SESSION-MENU` indica que el multi-raíz YA está abierto, o `{workspace}-knowledge` ya figura como carpeta raíz del workspace actual), **NO ofrezcas recargar ni reabrir la ventana**: indica que el workspace ya está activo y salta al Turno 4. No repitas la oferta si el usuario ya la rechazó o ya se ejecutó en la sesión.
3. Solo si la ventana NO está sobre el `.code-workspace`: ahora que el workspace, los permisos y las configuraciones están listos, presenta **única y exclusivamente la solicitud de reapertura de ventana**:
   - **Motivo:** Para que Kiro active el espacio de trabajo multi-raíz, cargue las configuraciones de MCP, las reglas de arquitectura del proyecto de conocimiento y aplique el steering correspondiente a cada carpeta, es indispensable abrir la ventana sobre el archivo `.code-workspace`.
   - **Aviso:** Explica que esta acción cerrará la conversación actual para reabrir Kiro ya posicionado dentro del nuevo workspace configurado.
   - Pregunta:
     *"¿Deseas que recargue la ventana ahora ejecutando `kiro --reuse-window \"<raiz>\\<workspace>.code-workspace\"`? (Si prefieres hacerlo manualmente, puedes usar File > Open Workspace from File)."*
4. Con la autorización del usuario (o mediante el botón `Allow`), ejecuta la reapertura.

### Turno 4 (En la nueva ventana recargada)
Al abrir sobre el `.code-workspace`, el hook `SessionStart` entrega el menú rápido de sesión (`04-inicio-de-sesion.md`; si no hay hook, el agente ejecuta `Get-SessionMenu.ps1`). Dentro del onboarding, además:
1. Si `{workspace}-knowledge` no es un repo git, **ofrece versionarlo** (`02-bootstrap-knowledge.md`, paso 5): el usuario crea el repo vacío y te pasa la URL; tú haces commit inicial y push en la rama **`master`** (Regla 1.1).
2. Sugiere el análisis inicial del workspace (arquitectura y diagramas Mermaid).
3. Pregunta la modalidad de trabajo (Regla 10.1: EVOLUCIÓN, MANTENIMIENTO, MIGRACIÓN, NUEVO, DUDAS E INVESTIGACIÓN).

Estas acciones no son un plan de implementación: la Regla 2.2 las exime de aprobación. Las preguntas al usuario (modalidad, MCP/BD, VPN) van después y nunca bloquean el bootstrap. Siguen requiriendo confirmación explícita: commit/push, comandos destructivos y escrituras en bases de datos.
