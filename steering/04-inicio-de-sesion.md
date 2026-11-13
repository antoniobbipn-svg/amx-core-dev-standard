---
inclusion: always
---
# Inicio de sesión: chequeo y menú rápido
Al primer mensaje de cada sesión nueva, antes de atender la petición, ejecuta en este orden y sin pedir confirmación (Regla 2.2):

0. **Bootstrap inicial del workspace** (`02-bootstrap-knowledge.md`):
   - Si falta `{workspace}-knowledge/` (con su `.kiro`) o `{workspace}.code-workspace`:
     Aplica estrictamente el **Flujo de Onboarding Inicial secuencial** de `00-amx-bootstrap-obligatorio.md` (Turno 1: Ejecutar `New-KnowledgeProject.ps1 -NoOpen` e informar únicamente la pregunta de permisos de consola). Queda estrictamente prohibido emitir el chequeo general de inicio o solicitar reapertura antes de resolver el onboarding paso a paso.
   - Antes de preguntar por permisos, ejecuta `Get-SessionMenu.ps1` y lee `Permisos de consola`: si `permissions.yaml` ya permite `shell` y `workflow` (`replace_remaining`), NO ofrezcas modificarlo.
   - Antes de ofrecer recargar la ventana, lee `Ventana`: si el workspace multi-raíz ya está abierto (o `{workspace}-knowledge` ya es carpeta raíz), NO ofrezcas recargar ni reabrir.
   - Si todo ya existe (el workspace ya fue reabierto y está configurado), omite el paso 0 y procede con el menú (paso 1).

1. **Menú rápido de inicio** (solo lectura, una sola vez por sesión):
   - **Con hook:** el hook `SessionStart` del proyecto de conocimiento ejecuta `scripts/Get-SessionMenu.ps1` (sin costo de modelo) y deja en tu contexto un bloque que empieza con `[AMX-SESSION-MENU`. Úsalo tal cual: **no releas** `mcp.json`, los `INDEX.md` ni `permissions.yaml`, porque el chequeo ya se hizo.
   - **Sin hook** (carpeta abierta sin el proyecto de conocimiento como raíz, o power no instalado en `~/.kiro/powers/installed`): no hagas el chequeo leyendo archivos uno por uno. Ejecuta una sola vez `& <ruta-del-power>\scripts\Get-SessionMenu.ps1` (con `-ExecutionPolicy Bypass` si la política lo bloquea) y usa su salida igual que la del hook.
   - **Cómo presentarlo** (lo indica el propio bloque):
     - Si el primer mensaje del usuario es un saludo o no trae una petición concreta, responde **solo** con el bloque `MENÚ`, tal cual.
     - Si trae una petición concreta, atiéndela (aplicando la Regla 10.1 si la modalidad no es clara) y cierra con una línea: *Escribe "menú" para ver las opciones rápidas.*
     - Cuando el usuario elija un número, ejecuta la acción correspondiente de la sección `ACCIONES` (no la muestres). Si escribe "menú", vuelve a mostrar el bloque.
   - No repitas el menú en mensajes posteriores salvo que el usuario lo pida.

## Qué calcula el script (referencia)
`Get-SessionMenu.ps1` es de solo lectura y nunca imprime credenciales. Calcula:
1. **Arquitectura:** semilla si `01-arquitectura-y-contexto.md` conserva `<master|main>` o secciones "Pendiente" → sugiere el análisis inicial (Regla 11.2).
2. **MCP centralizado** (`{workspace}-knowledge/.kiro/settings/mcp.json`): servidores activos, sin configurar (placeholders `${...}`) y desactivados.
3. **Seguimiento:** filas `abierto` y `promover: pendiente` de `tasks/`, `plans/` y `tests/` (`03-seguimiento-tareas.md`).
4. **Permisos de consola** (`~/.kiro/settings/permissions.yaml`, regla `capability: shell` con `effect: allow`).
5. **Git:** si `{workspace}-knowledge` está versionado (Regla 3.1).

El menú se define en `templates/menu.json` del power: opciones base (modalidad, MCP, documentación, pruebas, seguridad, Claro Atlas) y sugerencias condicionales según el estado anterior. Para agregar o cambiar opciones se edita ese archivo, no el script.

## Hook gestionado por el power
- `.kiro/hooks/session-start-sugerencias.json` en el proyecto de conocimiento es del power, no del usuario. Es un hook `command` mínimo que invoca el script instalado en `~/.kiro/powers/installed/amx-core-dev-standard`; si el power no está instalado, no hace nada.
- Si falta, o su contenido difiere de `templates/hooks/session-start-sugerencias.json` del power, créalo o sobrescríbelo con la plantilla sin preguntar. Lo más simple: ejecuta `New-KnowledgeProject.ps1 -NoOpen`, que lo sincroniza.
- Nunca modifiques `01-arquitectura-y-contexto.md`, `mcp.json`, `tasks/`, `plans/`, `tests/` ni `docs/`: son del usuario.
