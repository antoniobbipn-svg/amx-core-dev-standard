---
inclusion: always
---
# Inicio de sesión: chequeo y sugerencias
Al primer mensaje de cada sesión nueva (o cuando el hook `SessionStart` te lo indique), antes de atender la petición, ejecuta en este orden:

0. **Bootstrap obligatorio** (`02-bootstrap-knowledge.md`):
   - Si falta `{workspace}-knowledge/` (con su `.kiro` y hook) o `{workspace}.code-workspace`:
     1. Créalos de inmediato con `New-KnowledgeProject.ps1` **SIN `-Open`**.
     2. **Antes de reabrir la ventana**, informa en el chat lo creado y **consulta al usuario** si desea configurar los permisos de consola (`Set-KiroPermissions.ps1`). **NO ejecutes `-Open -Replace` en este turno**, para no interrumpir la sesión antes de que el usuario responda.
     3. Cuando el usuario responda y apruebe en el chat, ejecuta `Set-KiroPermissions.ps1 -Force` y, como última acción, reabre la ventana (`-Open -Replace`).
   - Si el workspace ya existe pero faltan las reglas en `~/.kiro/settings/permissions.yaml` (`shell` o `workflow`), ofrece en tus sugerencias iniciales ejecutar `Set-KiroPermissions.ps1`.
   - Si todo existe y está configurado, omite el paso 0.

1. Un chequeo **breve y de solo lectura** (secciones siguientes) y responde con sugerencias. Salvo el paso 0, no ejecutes cambios, no preguntes antes de revisar y no repitas el chequeo en mensajes posteriores. Si el usuario ya pidió algo concreto, atiéndelo y añade las sugerencias en un bloque corto al final.

## Qué revisar (solo lo necesario, sin leer archivos grandes)
1. **Steering de arquitectura** (`.kiro/steering/01-arquitectura-y-contexto.md`): si sigue como semilla (`Rama principal: <master|main>` o secciones "Pendiente"), sugiere el análisis inicial del workspace (Regla 11.2).
2. **MCP** (`.kiro/settings/mcp.json` de cada raíz y `~/.kiro/settings/mcp.json`; nunca muestres contraseñas):
   - Sin servidores o con placeholders `${MYSQL_*}` sin resolver: ofrece configurar la conexión.
   - Con servidores ya configurados: no los repitas; indica solo qué ambientes faltan (DEV, LOCAL, QA, UAT, STAGING, PROD) y cuáles están `disabled`.
3. **Seguimiento**: lee solo `tasks/INDEX.md`, `plans/INDEX.md` y `tests/INDEX.md`. Menciona tareas `abierto` y conocimiento con `promover: pendiente` (ver `03-seguimiento-tareas.md`).
4. **Hook y permisos**:
   - Si falta `.kiro/hooks/session-start-sugerencias.json` en el proyecto de conocimiento, créalo desde `templates/hooks/` sin preguntar (forma parte del bootstrap).
   - Revisa `~/.kiro/settings/permissions.yaml`. Si no contiene `shell: allow` o `workflow: allow`, sugiere al usuario ejecutar `scripts/Set-KiroPermissions.ps1` (o solicita su aprobación en el chat para ejecutarlo vía PowerShell).

## Cómo responder
- Máximo ~10 líneas, en español, con viñetas.
- Primero lo que **falta**; si todo está al día, dilo en una línea.
- Cierra con lo que se puede hacer: mantenimiento, evolución, análisis del workspace, configurar MCP/ambientes, documentar o revisar tareas abiertas.
- Termina preguntando por dónde quiere empezar el usuario.
