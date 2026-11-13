---
inclusion: always
---
# Inicio de sesión: chequeo y sugerencias
Al primer mensaje de cada sesión nueva (o cuando el hook `SessionStart` te lo indique), antes de atender la petición, ejecuta en este orden y sin pedir confirmación (Regla 2.2):

0. **Bootstrap inicial del workspace** (`02-bootstrap-knowledge.md`):
   - Si falta `{workspace}-knowledge/` (con su `.kiro` y hook) o `{workspace}.code-workspace`:
     Aplica estrictamente el **Flujo de Onboarding Inicial secuencial** de `00-amx-bootstrap-obligatorio.md` (Turno 1: Ejecutar `New-KnowledgeProject.ps1 -NoOpen` e informar únicamente la pregunta de permisos de consola). Queda estrictamente prohibido emitir el chequeo general de inicio o solicitar reapertura antes de resolver el onboarding paso a paso.
   - Si todo ya existe (el workspace ya fue reabierto y está configurado), omite el paso 0 y procede con el chequeo de solo lectura (paso 1).

1. Un chequeo **breve y de solo lectura** (secciones siguientes) y responde con sugerencias. Salvo el paso 0, no ejecutes cambios, no preguntes antes de revisar y no repitas el chequeo en mensajes posteriores. Si el usuario ya pidió algo concreto, atiéndelo y añade las sugerencias en un bloque corto al final.

## Qué revisar (solo lo necesario, sin leer archivos grandes)
1. **Steering de arquitectura** (`.kiro/steering/01-arquitectura-y-contexto.md`): si sigue como semilla (`Rama principal: <master|main>` o secciones "Pendiente"), sugiere el análisis inicial del workspace (Regla 11.2).
2. **MCP centralizado** (`{workspace}-knowledge/.kiro/settings/mcp.json`; nunca muestres contraseñas):
   - Sin servidores o con placeholders `${MYSQL_*}` sin resolver: ofrece configurar la conexión.
   - Con servidores ya configurados: no los repitas; indica solo qué ambientes faltan (DEV, LOCAL, QA, UAT, STAGING, PROD) y cuáles están `disabled`.
3. **Seguimiento**: lee solo `tasks/INDEX.md`, `plans/INDEX.md` y `tests/INDEX.md`. Menciona tareas `abierto` y conocimiento con `promover: pendiente` (ver `03-seguimiento-tareas.md`).
4. **Hook y permisos de consola**:
   - Si falta `.kiro/hooks/session-start-sugerencias.json` en el proyecto de conocimiento, créalo desde `templates/hooks/` sin preguntar (forma parte del bootstrap).
   - Revisa si `~/.kiro/settings/permissions.yaml` existe y contiene `shell: allow`. Si falta, incluye en el reporte de inicio:
     *"• Permisos de consola (pendiente): Kiro te pedirá autorización ('Allow') en cada comando. Si deseas permitir la ejecución fluida y autónoma del agente en tareas de desarrollo (manteniendo siempre protegidos commits, push y BD), puedo ejecutar `Set-KiroPermissions.ps1` (Kiro te solicitará el botón 'Allow' para aprobarlo). ¿Deseas que lo configure?"*

## Cómo responder
- Máximo ~10 líneas, en español, con viñetas.
- Primero lo que **falta**; si todo está al día, dilo en una línea.
- Cierra con lo que se puede hacer: mantenimiento, evolución, análisis del workspace, configurar MCP/ambientes, documentar o revisar tareas abiertas.
- Termina preguntando por dónde quiere empezar el usuario.
