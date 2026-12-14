---
inclusion: always
---
# Seguimiento de tareas, planes y pruebas
Kiro no lee solo `tasks/`, `plans/` ni `tests/` del proyecto `{workspace}-knowledge` (están fuera de `.kiro`). Esta convención permite saber qué se resolvió y qué conocimiento falta en el steering de arquitectura. No relaja la Regla 1 ni la 2.1: todo commit/push sigue requiriendo confirmación explícita.
## Frontmatter obligatorio
Todo `.md` de `tasks/`, `plans/` y `tests/` (excepto `INDEX.md`) empieza así:
```yaml
---
estado: abierto            # abierto | cerrado
fecha: YYYY-MM-DD          # creación
proyecto: <carpeta del proyecto de código>
rama: <rama donde está el cambio>
promover: pendiente        # pendiente | hecho | no-aplica
---
```
Plantilla en `templates/seguimiento-frontmatter.md` del power.
## Qué significa el estado
- `abierto`: el cambio NO está aún en la rama principal. Subirlo a una rama distinta la deja abierta.
- `cerrado`: el cambio ya se fusionó (merge) a la rama principal.
- Rama principal: se detecta, no se supone. `git symbolic-ref --short refs/remotes/origin/HEAD`; si falla, `master` o `main`, la que exista en `origin`. Si el proyecto usa otra, el steering `01-arquitectura-y-contexto.md` lo declara en la línea `Rama principal: <master|main>` (sección 0 de la semilla) y prevalece sobre la detección. Si conserva el valor `<master|main>` sin reemplazar, ignóralo y detecta.
- `promover`: `pendiente` si hay conocimiento que debe pasar al steering de arquitectura; `hecho` una vez promovido; `no-aplica` si no hay nada que promover.
## INDEX.md
Cada carpeta (`tasks/`, `plans/`, `tests/`) tiene un `INDEX.md` con una fila por archivo: nombre, estado, rama, promover y resumen de una línea. El agente lo actualiza al crear, subir o cerrar un archivo, en el mismo cambio. `INDEX.md` es un resumen: ante discrepancia, mandan los archivos.
## Comportamiento del agente
1. Al iniciar una tarea: lee los tres `INDEX.md` (son cortos) y avisa de los abiertos o con `promover: pendiente` relacionados con el proyecto o la rama en curso. Abre un archivo solo si hace falta.
2. Al crear un plan, informe o doc QA: crea el archivo con frontmatter (`estado: abierto`, rama actual), escribe la caja de contexto (Regla 10.6) al inicio del informe o plan y agrega su fila al índice.
3. Al subir cambios (Regla 1): es **obligatorio** subir TAMBIÉN el `.md` de la tarea abierta relacionada, con `estado`, `rama` e índice actualizados. Al pedir la confirmación de commit/push del código, lista también el commit del `.md`; no subas nada sin esa confirmación explícita en el mismo turno.
4. Al cerrar: detecta el merge a la rama principal, pasa `estado: cerrado` y actualiza el índice, solo con evidencia de merge o confirmación del usuario (ver Detección de merge).
5. Al terminar: si hay conocimiento que cumple el criterio de la Regla 3, promuévelo de forma concisa a `01-arquitectura-y-contexto.md` (el detalle va a `docs/<proyecto>/`) y marca `promover: hecho`.
## Detección de merge (en este orden)
Usa el repo del proyecto de código (`proyecto`), la rama del frontmatter y la rama principal (ver arriba). Haz `git fetch` antes.
1. Ancestría: `git merge-base --is-ancestor origin/<rama> origin/<principal>`. Si devuelve 0, hay merge: cierra.
2. Si falla (squash o rebase, la rama no es ancestro): busca en la rama principal el título corto del commit, en el formato obligatorio de la Regla 10.3 (p. ej. `evo: titulo corto`, `mantto(folio): titulo`): `git log origin/<principal> --grep="<titulo corto>" --oneline`. Si aparece, cierra.
3. Solo si tampoco se encuentra, pregunta al usuario una vez si la rama ya se fusionó, antes de pasar a `cerrado`.
Nunca cierres sin evidencia (1 o 2) o confirmación explícita del usuario (3). Si el usuario dice que no, deja `abierto`.
## INDEX.md faltante o vacío
Si falta el `INDEX.md` de `tasks/`, `plans/` o `tests/`, o está vacío, el agente lo crea desde `templates/knowledge/<sec>/INDEX.md` del power y lo **puebla** con los `.md` que ya existan en esa carpeta:
- Una fila por archivo: nombre, estado, rama, promover y resumen de una línea.
- Si un archivo no tiene frontmatter, propón uno (`estado: abierto`, `promover: pendiente`, `rama` deducida si es posible, p. ej. del historial git o del contenido) y avisa al usuario de los archivos afectados. Los cambios a esos archivos siguen sujetos a la Regla 1 al subirlos.
- No sobrescribas contenido existente del índice: solo agrega las filas de archivos que aún no tengan una.
- `New-KnowledgeProject.ps1` hace lo mismo al volver a ejecutarse sobre un workspace ya creado (idempotente; no toca otros archivos ni filas existentes, ni escribe frontmatter).
## Repos distintos (código y conocimiento)
`{workspace}-knowledge` puede ser un repo git distinto al del proyecto de código.
- "Subir también el md" = un commit/push propio en el repo de conocimiento, cuyo mensaje cita la rama del cambio de código (p. ej. `docs: tarea abierta, rama mantto/0023-login`). Si el proyecto de conocimiento no es repo git, solo se edita el archivo.
- Detección de merge: ver la sección siguiente. Usa el repo del proyecto de código indicado en `proyecto`.
- Cerrar un archivo también implica un commit en el repo de conocimiento, sujeto a la Regla 1.
- **Verificación al terminar un trabajo (Regla 3.1):** Al finalizar cualquier tarea, entrega o resolución de bug, el asistente verifica si `{workspace}-knowledge` ya está versionado en Git. Si no lo está, sugiere al usuario versionarlo para permitir la colaboración y el enriquecimiento continuo del conocimiento entre todos los desarrolladores del equipo.
## Revisión bajo demanda
Ante "revisa los pendientes del workspace" (o similar):
1. Recorre los tres `INDEX.md`.
2. Abre solo archivos con `estado: abierto` o `promover: pendiente`.
3. Contrasta el índice con los archivos reales (frontmatter y archivos sin fila o filas huérfanas) y corrige el índice.
4. Para los abiertos, verifica el merge según la sección anterior.
5. Entrega un resumen: resuelto (cerrado), abierto, y conocimiento faltante por promover.
## Riesgo
Depende de que el agente mantenga frontmatter e índices al día. Por eso la revisión no confía en el índice: contrasta con los archivos reales y con git.
