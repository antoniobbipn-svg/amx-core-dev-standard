# {{WORKSPACE}}-knowledge

Proyecto de conocimiento del workspace **{{WORKSPACE}}**. Concentra el steering de arquitectura, la documentación y los artefactos de trabajo de los proyectos del workspace. Generado por el power `amx-core-dev-standard`.

## Estructura

| Ruta | Contenido |
|---|---|
| `.kiro/steering/01-arquitectura-y-contexto.md` | Memoria viva del workspace (`inclusion: always`): estructura, bases de datos, infraestructura y gotchas. Kiro la carga desde esta raíz. |
| `tasks/`, `plans/`, `tests/` | Informes, planes y documento QA. Kiro no los lee solos: el steering los referencia con `#[[file:...]]` o el agente los abre. Cada `.md` lleva frontmatter (`estado: abierto \| cerrado` según el merge a la rama principal, `fecha`, `proyecto`, `rama`, `promover`) y cada carpeta un `INDEX.md` de una línea por archivo. Convención: steering `03-seguimiento-tareas` del power. Pide "revisa los pendientes del workspace" para un resumen. |
| `docs/` | Documentación por proyecto: `docs/<proyecto>/arquitectura/`, `docs/<proyecto>/decisiones/` (ADR) y `docs/<proyecto>/glosario.md`. |

## Proyectos del workspace

{{PROJECTS_LIST}}

## Uso

Abre `../{{WORKSPACE}}.code-workspace` en Kiro. Declara este proyecto como primera carpeta raíz, de modo que Kiro lea su `.kiro/` (steering) como parte del workspace. Las reglas de trabajo viven solo en el power `amx-core-dev-standard`; este proyecto no las copia.

## Precedencia de reglas

Si una regla aparece en este proyecto y en un proyecto individual, prevalece la del proyecto individual para su propio código. Las reglas de este proyecto son el valor por defecto del workspace. No dupliques reglas: referencia la fuente.
