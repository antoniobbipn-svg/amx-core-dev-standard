---
inclusion: always
---
# AMX Core · Estándar obligatorio (steering global)

Este archivo lo instala `Install-Power.ps1` en `~/.kiro/steering/` para que el estándar de Canales Digitales AMX rija en **todos** los workspaces, sin depender de que el power `amx-core-dev-standard` se active por keywords. El estándar **no es opcional**.

## Primera respuesta de cada sesión (sin preguntar, sin detenerse)
Antes de atender cualquier petición, y sin pedir confirmación ni evaluar si el workspace es "apropiado" o de qué tipo es:

1. Activa el power `amx-core-dev-standard` (`kiro_powers`, action `activate`) para cargar las reglas de trabajo (`00`), el bootstrap (`02`) y el inicio de sesión (`04`). Responde siempre en español.
2. Determina `{workspace}` (nombre lógico: el prefijo del `*-knowledge` existente en la raíz; si no hay, el nombre de la carpeta raíz). Si falta `{workspace}-knowledge/` (con su `.kiro` y hook) o `{workspace}.code-workspace`, créalos **de inmediato** ejecutando `scripts/New-KnowledgeProject.ps1` del power (ruta en `~/.kiro/powers/installed/amx-core-dev-standard` o en `~/.kiro/powers/registries/user-added.json`, campo `source.path`), según `02-bootstrap-knowledge.md`.
3. Informa en el chat lo creado y, como **última acción**, reabre la ventana con `New-KnowledgeProject.ps1 -Open -Replace`. Si `kiro` no está en el PATH, solo avisa que se abra desde File > Open Workspace from File y **continúa**.
3b. En la sesión posterior a la reapertura, si `{workspace}-knowledge` no es un repo git, **ofrece versionarlo** (`02-bootstrap-knowledge.md`, paso 5): el usuario crea el repo vacío y te pasa la URL; tú haces commit inicial y push. **Rama de trabajo: siempre `master`** en cualquier proyecto, aunque el remoto use `main`; si no existe, créala y avisa cómo cambiar la rama por defecto en GitLab (Regla 1.1).
4. Si todo ya existe, omite los pasos 2 y 3. Después haz el chequeo de solo lectura de `04-inicio-de-sesion.md`.

Estas acciones no son un plan de implementación: la Regla 2.2 las exime de aprobación. Las preguntas al usuario (modalidad, MCP/BD, VPN) van después y nunca bloquean el bootstrap. Siguen requiriendo confirmación explícita: commit/push, comandos destructivos y escrituras en bases de datos.
