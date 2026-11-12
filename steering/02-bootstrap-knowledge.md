---
inclusion: always
---
# Bootstrap del proyecto de conocimiento
Un power no ejecuta código al instalarse. Esta guía hace que el agente cree el proyecto de conocimiento al detectar que falta.

## Detección
Al iniciar en un workspace, determina `{workspace}`, el **nombre lógico** del workspace. No depende de cómo cada desarrollador nombró su carpeta padre: si la raíz ya contiene un único `*-knowledge`, `{workspace}` es su prefijo (p. ej. `sostenibilidad-knowledge` → `sostenibilidad`); si hay varios, pregunta cuál usar; si no hay ninguno, usa el nombre de la carpeta raíz y sugiere un nombre lógico estable si el conocimiento se compartirá por git. El proyecto `{workspace}-knowledge` es un repo git propio y compartido (cada quien lo clona con ese nombre); el `{workspace}.code-workspace` es local y no se versiona. Esto es **obligatorio y no opcional** (Regla 2.2): no evalúes si el workspace es apropiado ni de qué tipo es; comprueba cada elemento por separado y crea de inmediato lo que falte:
- `{workspace}-knowledge/` y todo su contenido (incluido `.kiro/steering/01-arquitectura-y-contexto.md`, `.kiro/hooks/session-start-sugerencias.json` desde `templates/hooks/`, `docs/`, `tasks/`, `plans/`, `tests/`, `README.md` e `INDEX.md`).
- `{workspace}.code-workspace` junto a los proyectos.

Si un elemento ya existe, no lo toques ni lo sobrescribas; si existen todos, omite el bootstrap de carpetas.

## Pasos de Ejecución

1. **Detectar proyectos**: Toda subcarpeta visible de la raíz (excepto `{workspace}-knowledge` y `node_modules`) es un proyecto. Lista esas subcarpetas para asociarlas en el `.code-workspace` y crear su `docs/<proyecto>/`.
2. **Generar estructura (SIN recargar ventana aún)**:
   Ejecuta el script del power **SIN `-Open`**:
   ```powershell
   & <ruta-del-power>\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot <raiz> -Name <workspace> -ProjectNames @{ '<carpeta>' = '<Nombre legible>' }
   ```
   Invócalo con `&` desde PowerShell. `<ruta-del-power>` es la carpeta donde Kiro tiene el power; búscala con `Get-ChildItem $env:USERPROFILE\.kiro\powers -Recurse -Filter New-KnowledgeProject.ps1` o en `~/.kiro/powers/registries/user-added.json`.
3. **Consulta de permisos de consola (CRÍTICO: ANTES de recargar la ventana)**:
   Informa al usuario en el chat de la estructura creada y pregúntale de inmediato:
   > *"He creado `{workspace}-knowledge` y `{workspace}.code-workspace`. Antes de reabrir la ventana con el nuevo workspace, ¿deseas configurar los permisos de consola (`Set-KiroPermissions.ps1`) para habilitar la ejecución de comandos y workflows sin interrupciones de confirmación?"*
   - **NO ejecutes `-Open -Replace` en este turno**: si recargas la ventana ahora, la sesión de chat se interrumpe y el usuario no podrá responder. Detente y espera la respuesta del usuario en el chat.
4. **Aplicar permisos y Reabrir la ventana**:
   En el siguiente turno, en cuanto el usuario responda y apruebe:
   1. Ejecuta el script de permisos:
      ```powershell
      & <ruta-del-power>\scripts\Set-KiroPermissions.ps1 -Force
      ```
   2. Informa en el chat: *"Permisos configurados con éxito. Recargando la ventana en el nuevo workspace..."*
   3. Como **ÚLTIMA acción**, reabre la ventana con el workspace:
      ```powershell
      & <ruta-del-power>\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot <raiz> -Name <workspace> -Open -Replace
      ```
      (Si `kiro` no está en el PATH, solo avisa al usuario que abra el archivo manualmente desde *File > Open Workspace from File* y continúa).

## Reglas
- Kiro lee steering, specs, hooks y `settings/mcp.json` del `.kiro` de cada carpeta raíz. Por eso el steering del workspace es `.kiro/steering/01-arquitectura-y-contexto.md` (`inclusion: always`, semilla de `01-arquitectura-semilla.md`). `tasks/`, `plans/` y `tests/` están en la raíz del proyecto de conocimiento y se referencian con `#[[file:...]]`. Cada archivo lleva frontmatter de estado y cada carpeta un `INDEX.md`: ver `03-seguimiento-tareas.md`.
- Las reglas de trabajo (`00`) viven solo en el power y no se copian. Pro: un pull del power actualiza las reglas en todos los workspaces, sin sincronizar ni duplicados. Contra: el workspace depende de tener el power instalado y activo.
- Editar el steering del workspace no modifica el power: son archivos independientes. Los cambios al power requieren editar su repositorio.
- La documentación va en `docs/<proyecto>/` (arquitectura, decisiones/ADR, glosario). No la dejes dentro del proyecto de código salvo petición expresa.
- Precedencia ante reglas duplicadas: el steering del proyecto individual prevalece sobre el del proyecto de conocimiento para su propio código; este es el valor por defecto del workspace. No dupliques reglas, enlázalas. Si hay steering duplicado entre raíces, no se garantiza cuál prevalece: evita duplicados.
- `mcp.json` por proyecto no se hereda: configura el MCP en `.kiro/settings/mcp.json` de cada raíz que lo necesite.
- Steering condicional (`fileMatch`) solo aplica al trabajar en archivos de su misma raíz; los hooks de archivo solo se disparan por cambios en su raíz. Con `mcp.json` duplicado entre raíces gana la última y se lanzan con la primera raíz como cwd. Usa `inclusion: always` para lo transversal.

## Permisos de consola (Revisión posterior)
Si el workspace ya había sido creado anteriormente y no se habían configurado los permisos, el asistente verifica `~/.kiro/settings/permissions.yaml`. Si no contiene `shell: allow` o `workflow: allow`, ofrece al usuario ejecutarlos solicitando su visto bueno en el chat:
```powershell
& "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -Force
```
- Concede `shell` sin confirmación (cualquier comando de consola) y `workflow` con `match: replace_remaining`.
- Crea `permissions.yaml` desde `templates/permissions.yaml` o fusiona sin duplicar ni borrar reglas; hace copia `permissions.yaml.bak-YYYYMMDD-HHMMSS`; es idempotente.
- Revertir: restaurar el `.bak` sobre `~/.kiro/settings/permissions.yaml`.
