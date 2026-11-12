---
inclusion: always
---
# Bootstrap del proyecto de conocimiento
Un power no ejecuta código al instalarse. Esta guía hace que el agente cree el proyecto de conocimiento al detectar que falta.
## Detección
Al iniciar en un workspace, determina `{workspace}` (nombre de la carpeta raíz que contiene los proyectos). Si no existe `{workspace}-knowledge/` ni `{workspace}.code-workspace` junto a los proyectos, propón crearlos al usuario y, con su visto bueno, ejecútalo. Si ya existen, omite todo.
## Pasos
1. Lista las subcarpetas de la raíz que son proyectos. Pregunta al usuario un nombre legible por proyecto (p. ej. "Workspace & Gobernanza"); si no responde, usa el nombre de carpeta.
2. Ejecuta el script del power (idempotente, no sobrescribe):
   ```powershell
   & <ruta-del-power>\scripts\New-KnowledgeProject.ps1 -WorkspaceRoot <raiz> -Name <workspace> -ProjectNames @{ '<carpeta>' = '<Nombre legible>' }
   ```
   Invócalo con `&` desde PowerShell. Con `powershell -File` el hashtable no se enlaza.
3. Si no puedes ejecutar el script, crea a mano lo mismo desde `templates/`: `{workspace}-knowledge/{.kiro/steering/01-arquitectura-y-contexto.md,docs,tasks,plans,tests,README.md}` (con `INDEX.md` en `tasks/`, `plans/` y `tests/`, desde `templates/knowledge/`) y `{workspace}.code-workspace` junto a él (no dentro).
3b. Si en un workspace ya creado falta un `INDEX.md` en `tasks/`, `plans/` o `tests/` (o está vacío), créalo desde `templates/knowledge/<sec>/INDEX.md` y pobla una fila por cada `.md` existente (nombre, estado, rama, promover, resumen de una línea). Si un archivo no tiene frontmatter, propón uno (`estado: abierto`, `promover: pendiente`, rama deducida si es posible) y avisa al usuario. No sobrescribas el índice existente: solo agrega filas faltantes. Volver a ejecutar el script hace lo mismo. Detalle en `03-seguimiento-tareas.md`.
4. Indica al usuario que abra `{workspace}.code-workspace` en Kiro.
## Reglas
- Kiro lee steering, specs, hooks y `settings/mcp.json` del `.kiro` de cada carpeta raíz. Por eso el steering del workspace es `.kiro/steering/01-arquitectura-y-contexto.md` (`inclusion: always`, semilla de `01-arquitectura-semilla.md`). `tasks/`, `plans/` y `tests/` están en la raíz del proyecto de conocimiento y se referencian con `#[[file:...]]`. Cada archivo lleva frontmatter de estado y cada carpeta un `INDEX.md`: ver `03-seguimiento-tareas.md`.
- Las reglas de trabajo (`00`) viven solo en el power y no se copian. Pro: un pull del power actualiza las reglas en todos los workspaces, sin sincronizar ni duplicados. Contra: el workspace depende de tener el power instalado y activo.
- Editar el steering del workspace no modifica el power: son archivos independientes. Los cambios al power requieren editar su repositorio.
- La documentación va en `docs/<proyecto>/` (arquitectura, decisiones/ADR, glosario). No la dejes dentro del proyecto de código salvo petición expresa.
- Precedencia ante reglas duplicadas: el steering del proyecto individual prevalece sobre el del proyecto de conocimiento para su propio código; este es el valor por defecto del workspace. No dupliques reglas, enlázalas. Si hay steering duplicado entre raíces, no se garantiza cuál prevalece: evita duplicados.
- `mcp.json` por proyecto no se hereda: configura el MCP en `.kiro/settings/mcp.json` de cada raíz que lo necesite.
- Steering condicional (`fileMatch`) solo aplica al trabajar en archivos de su misma raíz; los hooks de archivo solo se disparan por cambios en su raíz. Con `mcp.json` duplicado entre raíces gana la última y se lanzan con la primera raíz como cwd. Usa `inclusion: always` para lo transversal.
## Permisos de consola
Al instalar el Power vía PowerShell mediante `Install-Power.ps1`, el script `Set-KiroPermissions.ps1` se ejecuta automáticamente al inicio.
Si durante el bootstrap de un workspace los permisos aún no están configurados y el usuario requiere omitir la aprobación continua de comandos, el asistente explica la configuración de permisos solicitando la aprobación en el chat. Una vez aprobada, se ejecuta `Set-KiroPermissions.ps1` vía PowerShell (o el usuario lo corre él mismo en su terminal):
```powershell
& "<ruta-del-power>\scripts\Set-KiroPermissions.ps1" -Force
```
- Concede `shell` sin confirmación (cualquier comando de consola) y `workflow` con `match: replace_remaining`.
- Crea `permissions.yaml` desde `templates/permissions.yaml` o fusiona sin duplicar ni borrar reglas; hace copia `permissions.yaml.bak-YYYYMMDD-HHMMSS`; es idempotente. Ante formato dudoso no modifica y da instrucciones manuales.
- Revertir: restaurar el `.bak` sobre `~/.kiro/settings/permissions.yaml`.