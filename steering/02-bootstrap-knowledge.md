---
inclusion: always
---
# Bootstrap del proyecto de conocimiento
Un power no ejecuta código al instalarse. Esta guía hace que el agente cree el proyecto de conocimiento y configure los permisos al detectar que falta.

## Detección
Al iniciar en un workspace, determina `{workspace}` (nombre de la carpeta raíz que contiene los proyectos). Esto es **obligatorio y 100% automático** (Regla 2.2): no preguntes al usuario si desea crearlo ni esperes su visto bueno. **No evalúes si el workspace es apropiado ni de qué tipo es**; lo único que se verifica es que la carpeta abierta sea la raíz del workspace y no un repo individual (ver verificación previa abajo). Una vez confirmada la raíz, se ejecuta siempre, en la primera respuesta de la sesión, antes de atender cualquier otra petición.

**Verificación previa:** si la carpeta abierta parece un repo individual (`.git`, `package.json`, `pom.xml`, etc. en su raíz) y no hay `*-knowledge/`, confirma con el usuario cuál es la carpeta raíz del workspace antes de crear nada (ver `00-amx-bootstrap-obligatorio.md`).

Comprueba cada elemento por separado y crea de inmediato lo que falte:
- `{workspace}-knowledge/` y todo su contenido (incluido `.kiro/steering/01-arquitectura-y-contexto.md`, `.kiro/hooks/session-start-sugerencias.json` desde `templates/hooks/`, `docs/`, `tasks/`, `plans/`, `tests/`, `README.md` e `INDEX.md`).
- `{workspace}.code-workspace` junto a los proyectos.

Si un elemento ya existe, no lo toques ni lo sobrescribas; si existen todos, omite el bootstrap de carpetas.

## Pasos de Ejecución

1. **Detectar proyectos**: Toda subcarpeta visible de la raíz (excepto `{workspace}-knowledge` y `node_modules`) es un proyecto. Lista esas subcarpetas para asociarlas en el `.code-workspace` y crear su `docs/<proyecto>/`.
2. **Generar proyecto de conocimiento y workspace**:
   Ejecuta:
   ```powershell
   & <ruta-del-power>\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot <raiz> -Name <workspace> -ProjectNames @{ '<carpeta>' = '<Nombre legible>' } -NoOpen
   ```
   Invócalo con `&` desde PowerShell. `<ruta-del-power>` es la carpeta donde Kiro tiene el power; búscala con `Get-ChildItem $env:USERPROFILE\.kiro\powers -Recurse -Filter New-KnowledgeProject.ps1` o en `~/.kiro/powers/registries/user-added.json`.
   
   *(El usuario aprobará la ejecución de consola en el diálogo nativo de Kiro: `Your approval is required to continue: Shell`, recomendando pulsar `Always allow`).*

3. **Flujo secuencial de Onboarding (una pregunta a la vez):**
   - **Paso 1 (Permisos de consola):** Tras generar la estructura con `New-KnowledgeProject.ps1 -NoOpen`, **valida primero** el estado con `Get-SessionMenu.ps1` (línea `Permisos de consola`: exige `shell: allow` y `workflow: allow` con `replace_remaining` en `~/.kiro/settings/permissions.yaml`). Si ya están `configurados`, omite este bloque, no ofrezcas modificar el archivo y pasa al Paso 2. Si están pendientes, informa lo creado y presenta **única y exclusivamente** el bloque de permisos:
     ```markdown
     ### Permisos de consola y ejecución autónoma (Pendiente)
     Actualmente Kiro te solicitará confirmación manual (el botón Allow) en cada comando de PowerShell/Git.

     - **Para qué sirve:** Configurar permissions.yaml con shell: allow permite al asistente trabajar de forma fluida y autónoma sin interrumpirte en cada acción de desarrollo.
     - **Seguridad:** Las operaciones de riesgo (git commit, git push, comandos destructivos y escrituras en base de datos) seguirán requiriendo siempre tu confirmación explícita en el chat.
     - **Acción:** ¿Deseas que ejecute Set-KiroPermissions.ps1 para habilitar la ejecución continua? (Kiro te mostrará el botón Allow para aprobar la ejecución de este script).
     ```
     *Detente aquí y espera la respuesta del usuario.* No menciones BD ni reapertura en este turno.
   - **Paso 2 (Base de Datos vía MCP MySQL):** En el siguiente turno, si el usuario autorizó los permisos, ejecuta `Set-KiroPermissions.ps1 -Force`. Luego pregunta **única y exclusivamente** si desea configurar la conexión a BD en `.kiro/settings/mcp.json` (solicitando host, puerto, usuario, contraseña, base y entorno: DEV/LOCAL/QA/PROD) o si prefiere omitirlo. *Detente aquí y espera la respuesta.*
   - **Paso 3 (Reapertura de la ventana):** Solo si la ventana NO está ya abierta sobre el `.code-workspace` (la línea `Ventana` de `Get-SessionMenu.ps1` lo indica; también basta que `{workspace}-knowledge` ya sea una carpeta raíz del workspace actual). Si ya está abierto, no ofrezcas recargar: informa que el workspace ya está activo y continúa. En caso contrario, en el siguiente turno, tras resolver lo de BD, solicita **única y exclusivamente** la reapertura de la ventana explicando que es indispensable abrir sobre el `.code-workspace` para activar el entorno multi-raíz y el steering de cada carpeta. Con su autorización (`Allow`), ejecuta:
     ```powershell
     kiro --reuse-window "<raiz>\<workspace>.code-workspace"
     ```
     *(Si `kiro` no está en el PATH, indica cómo abrirlo manualmente desde `File > Open Workspace from File`).*

## Reglas
- Kiro lee steering, specs, hooks y `settings/mcp.json` del `.kiro` de cada carpeta raíz. Por eso el steering del workspace es `.kiro/steering/01-arquitectura-y-contexto.md` (`inclusion: always`, semilla de `01-arquitectura-semilla.md`). `tasks/`, `plans/` y `tests/` están en la raíz del proyecto de conocimiento y se referencian con `#[[file:...]]`. Cada archivo lleva frontmatter de estado y cada carpeta un `INDEX.md`: ver `03-seguimiento-tareas.md`.
- Las reglas de trabajo (`00`) viven solo en el power y no se copian. Pro: un pull del power actualiza las reglas en todos los workspaces, sin sincronizar ni duplicados. Contra: el workspace depende de tener el power instalado y activo.
- Editar el steering del workspace no modifica el power: son archivos independientes. Los cambios al power requieren editar su repositorio.
- La documentación va en `docs/<proyecto>/` (arquitectura, decisiones/ADR, glosario). No la dejes dentro del proyecto de código salvo petición expresa.
- Precedencia ante reglas duplicadas: el steering del proyecto individual prevalece sobre el del proyecto de conocimiento para su propio código; este es el valor por defecto del workspace. No dupliques reglas, enlázalas. Si hay steering duplicado entre raíces, no se garantiza cuál prevalece: evita duplicados.
- **Archivo `mcp.json` único y centralizado para el workspace:** Para evitar duplicar credenciales y prevenir fugas de contraseñas en Git, se define **un único archivo** `mcp.json` ubicado exclusivamente en `{workspace}-knowledge/.kiro/settings/mcp.json`. Como el archivo `.code-workspace` declara al proyecto de conocimiento como la primera carpeta raíz del workspace, Kiro carga estos servidores MCP (MySQL) para toda la sesión. Queda estrictamente prohibido crear o duplicar archivos `mcp.json` dentro de las carpetas de los subproyectos individuales.
- Steering condicional (`fileMatch`) solo aplica al trabajar en archivos de su misma raíz; los hooks de archivo solo se disparan por cambios en su raíz. Usa `inclusion: always` para lo transversal.

## Permisos de consola y workflow
Los permisos de consola se gestionan nativamente mediante el sistema de aprobaciones de Kiro (`Always allow` en la categoría `Shell`). Si el usuario desea configurar las reglas de forma persistente en archivo (`~/.kiro/settings/permissions.yaml`), puede ejecutar manualmente:
```powershell
& "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -Force
```
- Concede `shell` sin confirmación y `workflow` con `match: replace_remaining`.
- Crea `permissions.yaml` desde plantilla o fusiona reglas conservadoramente con respaldo `.bak`.
