# Requirements Document

## Introduction

El power `amx-core-dev-standard` registrará el consumo de créditos de Kiro y las tareas o prompts en los que se empleó. Un script PowerShell lee en modo solo lectura las sesiones locales de Kiro (`%USERPROFILE%\.kiro\sessions`), extrae un registro por turno y lo acumula en un histórico propio del power que sobrevive a la limpieza de `~/.kiro/sessions`. El histórico NO vive en el proyecto `{workspace}-knowledge` ni se versiona: se guarda en una carpeta oculta (`.data\credits\`) dentro del power instalado, fuera de cualquier repositorio Git. La ocultación solo disuade la modificación accidental; la manipulación se hace detectable mediante un hash por fila encadenado y un manifiesto verificables con un modo `-Verify`. El histórico se materializa como CSV con esquema estable y versionado, pensado para una integración futura y opcional con un servicio REST de estadísticas y recomendaciones de uso eficiente. El registro se dispara con hooks de Kiro (`PostTaskExecution` y `AgentStop`) que no consumen créditos de modelo.

Base factual verificada en 14 sesiones locales (el esquema de Kiro no está documentado oficialmente y puede cambiar):

- Estructura: `sessions\<hash-workspace>\sess_<uuid>\{session.json,messages.jsonl}`.
- `messages.jsonl`: un evento JSON por línea con `id`, `timestamp` y `payload`.
- `payload.type = "usage_summary"`: `promptTurnSummaries[0].usage` (créditos del turno, `unit = "credit"`), `elapsedTime` (ms), `status`, `executionId`, `turnId`, `requestIds[]`. En sesiones recientes (17/11/2026) incluye `usedTools`; las del 13/11 no.
- `payload.type = "session_metadata"` con `key = "creditSplit"` y `value = {main, delegated, auxiliary}`. Es acumulativo: se emite muchas veces por `executionId` con valores crecientes, por lo que cuenta el último. Solo existe en sesiones recientes.
- No existen créditos por tool individual. Cualquier reparto por `usedTools` es una estimación.
- `payload.type = "user"`: `content`, `_meta.kiro.userMessageTag`, `peerPromptGeneration`.
- `session.json`: `id`, `title`, `agentMode` (vibe/spec), `specWorkflow`, `modelId`, `workspacePaths`, `rootPaths`, `createdAt`, `lastModifiedAt`, `status`. No contiene créditos.
- No existe un campo que identifique el número de tarea de spec.
- Verificado en la máquina del usuario: 14 sesiones (13 `vibe`, 1 `spec`), todas con `workspacePaths` en `session.json`. Algunas sesiones tienen varias raíces (hasta 5) y se agrupan en una misma carpeta hash; existe una carpeta `_global` para sesiones sin workspace; hay sesiones con `modelId` vacío.
- La carpeta `<hash-workspace>` no coincidió con el SHA-256 (16 hex) de ninguna ruta candidata probada (raíz con `\` o `/`, unidad en minúscula o mayúscula, archivo `.code-workspace`). Por eso el workspace se identifica leyendo `workspacePaths`/`rootPaths`, nunca calculando el hash.
- No existe `sessions\cli` en esta máquina; el almacenamiento de Kiro CLI no se pudo verificar (una fuente externa indica la misma estructura `sess_<uuid>` más archivos en `sessions\cli\`).
- La carpeta `~/.kiro/powers/installed/amx-core-dev-standard` contiene hoy solo `POWER.md` y `steering/`, y el power está registrado como `user-added` (el código fuente vive en el repositorio del power). El hook existente `templates/hooks/session-start-sugerencias.json` referencia `scripts\Get-SessionMenu.ps1` dentro de la carpeta instalada, donde hoy no existe, por lo que ese hook no hace nada.
- Según la documentación de Kiro (`kiro.dev/docs/hooks/types/` y `/actions/`), existen los triggers `PreTaskExecution` y `PostTaskExecution` (IDE y CLI V3), `AgentStop` (IDE, CLI y Web), `SessionStart`, `SessionEnd` (solo CLI V3), `PreToolUse`/`PostToolUse` y `PromptSubmit`. La acción `command` usa salida 0 (stdout al contexto del agente) u otro código (stderr al agente) y un timeout por defecto de 60 s.

Alcance: extracción, histórico, CSV, resumen, detección de manipulación, instalación y persistencia en el power instalado, integración con steering/hooks/menú y envío REST opcional. Quedan fuera el servicio REST y su lógica de recomendaciones (el power solo define el contrato de salida).

## Glossary

- **Power**: El power `amx-core-dev-standard` y sus artefactos (steering, scripts, templates, hooks).
- **Extractor**: Script PowerShell del Power (`scripts/Export-KiroCredits.ps1`, nombre provisional) que lee las sesiones de Kiro y actualiza el Historial.
- **Remitente**: Script PowerShell separado y opcional del Power (`scripts/Send-KiroCredits.ps1`, nombre provisional) que envía el CSV a un servicio REST.
- **Resumidor**: Componente del Power que calcula los agregados de consumo a partir del Historial.
- **Directorio_Sesiones**: Carpeta `%USERPROFILE%\.kiro\sessions` donde Kiro guarda sus sesiones.
- **Sesion**: Subcarpeta `sess_<uuid>` con `session.json` y `messages.jsonl`.
- **Turno**: Unidad de consumo identificada por `turnId` dentro de un `executionId`, con un evento `usage_summary`.
- **Registro_Turno**: Fila del Historial que describe un Turno.
- **Historial**: Conjunto acumulativo de Registros_Turno guardado por el Power en la Carpeta_Datos.
- **Power_Instalado**: Carpeta `%USERPROFILE%\.kiro\powers\installed\amx-core-dev-standard`.
- **Carpeta_Datos**: Carpeta oculta y no versionada donde el Power guarda el Historial; por defecto `<Power_Instalado>\.data\credits\`, sobrescribible con la variable de entorno `AMX_CREDITS_DATA_DIR`.
- **Instalador**: Script `Install-Power.ps1` del Power.
- **Row_Hash**: Valor de la columna `row_hash`: SHA-256 de los campos de la fila concatenado con el `row_hash` de la fila anterior (encadenado).
- **Manifiesto**: Archivo `manifest.json` de la Carpeta_Datos con el SHA-256 del CSV_Historial, el número de filas, el último Row_Hash y la fecha de sellado.
- **Modo_Verify**: Ejecución del Extractor con el parámetro `-Verify`, de solo lectura, que comprueba la integridad del Historial.
- **Raices_Sesion**: Conjunto de rutas de `workspacePaths` y `rootPaths` de `session.json`; una Sesión puede tener varias raíces.
- **Origen**: Valor `ide`, `cli` o `desconocido` de la columna `origen` que indica qué producto de Kiro generó la Sesión.
- **Clave_Turno**: Clave única de un Registro_Turno, compuesta por `session_id`, `execution_id` y `turn_id`.
- **CSV_Historial**: Archivo CSV del Historial con el esquema versionado.
- **Schema_Version**: Entero que identifica la versión del esquema del CSV_Historial (columna `schema_version`).
- **Rol_Credito**: Categoría de `creditSplit`: `main`, `delegated` o `auxiliary`.
- **Estimacion_Tool**: Reparto de créditos de un Turno entre sus `usedTools`; es una estimación, no una medición.
- **Nivel_Confianza**: Valor `exacta`, `inferida` o `desconocida` que califica la asociación de un Turno con una tarea de spec.
- **Identificador_Anonimo**: Valor derivado (hash con sal local) del usuario y la máquina que sustituye a los valores reales cuando la anonimización está activa.
- **Proyecto_Conocimiento**: Carpeta `{workspace}-knowledge` descrita en el steering `00-reglas-de-trabajo.md` (Regla 13). No almacena el Historial; solo recibe documentación QA y, de forma opcional, el resumen legible.
- **Hook_Registro**: Hook de Kiro con trigger `PostTaskExecution`, gestionado por el Power, que invoca al Extractor.
- **Hook_Respaldo**: Hook de Kiro con trigger `AgentStop`, gestionado por el Power, que invoca al Extractor para capturar turnos fuera de specs.
- **Indice_Tareas**: Archivo `tasks/INDEX.md` del Proyecto_Conocimiento.

## Requirements

### Requirement 1: Localización y validación de rutas de lectura

**User Story:** Como desarrollador, quiero que el Extractor lea solo las sesiones del workspace actual, para que no se acceda a datos ajenos ni a rutas no autorizadas.

#### Acceptance Criteria

1. WHEN el Extractor se ejecuta, THE Extractor SHALL resolver el Directorio_Sesiones a partir de `%USERPROFILE%\.kiro\sessions`.
2. WHEN el Extractor selecciona las Sesiones de un workspace, THE Extractor SHALL incluir únicamente las Sesiones cuyas Raices_Sesion contengan al menos una ruta igual a la ruta absoluta de cualquiera de las raíces del workspace indicado, comparando sin distinguir mayúsculas y minúsculas ni tipo de barra.
3. THE Extractor SHALL identificar el workspace de una Sesión leyendo siempre `workspacePaths` y `rootPaths` de `session.json` (o `.index\index.json` de la carpeta) y no SHALL calcular ni depender del nombre de la carpeta hash.
4. THE Extractor SHALL resolver cada ruta a su forma absoluta canónica antes de leerla.
5. IF una ruta resuelta queda fuera del Directorio_Sesiones, del workspace indicado o de la Carpeta_Datos, THEN THE Extractor SHALL omitir la ruta y registrar una advertencia con la ruta rechazada.
6. THE Extractor SHALL abrir los archivos de Kiro en modo de solo lectura y sin modificar su contenido.
7. WHERE el parámetro `-AllWorkspaces` está presente, THE Extractor SHALL incluir las Sesiones de todos los workspaces del Directorio_Sesiones, incluida la carpeta `_global`, y registrar en la salida que se amplió el alcance.
8. WHEN una Sesión tiene más de una ruta en sus Raices_Sesion, THE Extractor SHALL atribuir la Sesión al conjunto completo de raíces y SHALL incluirla cuando el filtro del workspace coincida con cualquiera de ellas.
9. WHILE el parámetro `-AllWorkspaces` no está presente, THE Extractor SHALL omitir las Sesiones de la carpeta `_global` (sesiones sin workspace).
10. IF el Directorio_Sesiones contiene la subcarpeta `cli`, THEN THE Extractor SHALL leer también las Sesiones `sess_<uuid>` de esa subcarpeta con las mismas reglas de lectura y validación.
11. THE Extractor SHALL asignar la columna `origen` con `cli` cuando la Sesión proviene de la subcarpeta `cli`, con `ide` cuando proviene de una carpeta de workspace o de `_global`, y con `desconocido` cuando no es posible determinarlo.

### Requirement 2: Extracción de créditos por turno

**User Story:** Como desarrollador, quiero obtener los créditos consumidos en cada turno, para saber cuánto cuesta cada interacción.

#### Acceptance Criteria

1. WHEN el Extractor lee un evento con `payload.type = "usage_summary"`, THE Extractor SHALL generar un Registro_Turno con `usage` de `promptTurnSummaries[0]` como créditos del Turno.
2. THE Extractor SHALL registrar por cada Registro_Turno: `timestamp` del evento en ISO-8601 UTC, `elapsedTime` en milisegundos, `status`, `executionId`, `turnId` y el número de elementos de `requestIds`.
3. THE Extractor SHALL registrar por cada Registro_Turno los datos de `session.json`: `id`, `title`, `agentMode`, `specWorkflow`, `modelId`, `createdAt` y `lastModifiedAt`.
4. IF `promptTurnSummaries[0].unit` es distinto de `credit`, THEN THE Extractor SHALL conservar el valor numérico, registrar la unidad encontrada y emitir una advertencia.
5. IF un evento `usage_summary` no contiene `promptTurnSummaries` o `usage`, THEN THE Extractor SHALL omitir el evento y registrar una advertencia con `session_id` y número de línea.
6. IF una línea de `messages.jsonl` no es JSON válido, THEN THE Extractor SHALL omitir la línea, registrar una advertencia con `session_id` y número de línea, y continuar con la línea siguiente.
7. THE Extractor SHALL tratar los créditos como número decimal con punto como separador, sin redondear los valores leídos.
8. IF `modelId` de `session.json` no existe o está vacío, THEN THE Extractor SHALL dejar `model_id` vacía y generar el Registro_Turno sin error.
9. THE Extractor SHALL registrar el campo `title` de `session.json` en la columna `title` del Historial.

### Requirement 3: Créditos por rol (creditSplit)

**User Story:** Como analista de uso, quiero ver los créditos por rol main, delegated y auxiliary, para entender qué parte del consumo corresponde al agente principal, a subagentes y a tareas internas.

#### Acceptance Criteria

1. WHEN existen eventos `session_metadata` con `key = "creditSplit"` para un `executionId`, THE Extractor SHALL tomar el evento con el mayor `timestamp` de ese `executionId` como valor final de `main`, `delegated` y `auxiliary`.
2. IF dos eventos `creditSplit` de un mismo `executionId` tienen el mismo `timestamp`, THEN THE Extractor SHALL tomar el que aparece más tarde en el archivo.
3. THE Extractor SHALL asignar los créditos por rol a los Registros_Turno del `executionId` mediante la columna `credits_main`, `credits_delegated` y `credits_auxiliary`.
4. WHEN un `executionId` contiene más de un Turno, THE Extractor SHALL registrar los créditos por rol a nivel de `executionId` y marcar la columna `credit_split_scope` con el valor `execution`.
5. IF una Sesión no contiene eventos `creditSplit`, THEN THE Extractor SHALL dejar vacías las columnas de roles y marcar `credit_split_scope` con el valor `ausente`.
6. THE Power SHALL documentar que `creditSplit` mide créditos por rol y no por operación, y que la interpretación de `main`, `delegated` y `auxiliary` es probable pero no confirmada.

### Requirement 4: Tolerancia a cambios de esquema de Kiro

**User Story:** Como mantenedor del Power, quiero que el Extractor tolere campos ausentes y cambios de esquema, para que una actualización de Kiro no rompa el registro.

#### Acceptance Criteria

1. IF un campo opcional no existe en un evento o en `session.json`, THEN THE Extractor SHALL dejar vacía la columna correspondiente y continuar sin error.
2. IF un tipo de `payload.type` no es conocido, THEN THE Extractor SHALL ignorar el evento y contarlo en el resumen de ejecución.
3. THE Extractor SHALL registrar en cada Registro_Turno la columna `source_schema_flags` con los datos ausentes del Turno (`sin_creditSplit`, `sin_usedTools`, `sin_modelId`).
4. WHEN el Extractor finaliza, THE Extractor SHALL mostrar el número de Sesiones leídas, Registros_Turno nuevos, Registros_Turno ya existentes, líneas omitidas y eventos de tipo desconocido.
5. IF una Sesión de 13/11 no contiene `usedTools` ni `creditSplit`, THEN THE Extractor SHALL generar el Registro_Turno con los créditos totales y las columnas dependientes vacías.

### Requirement 5: Sesiones en curso y archivos grandes

**User Story:** Como desarrollador, quiero ejecutar el Extractor mientras Kiro escribe, para registrar el consumo sin cerrar la sesión.

#### Acceptance Criteria

1. THE Extractor SHALL abrir `messages.jsonl` con acceso compartido de lectura y escritura para permitir que Kiro siga escribiendo.
2. IF la última línea de `messages.jsonl` está incompleta o no es JSON válido, THEN THE Extractor SHALL ignorarla sin contarla como error y procesarla en la ejecución siguiente.
3. THE Extractor SHALL leer `messages.jsonl` línea por línea sin cargar el archivo completo en memoria.
4. IF `messages.jsonl` no puede abrirse por bloqueo, THEN THE Extractor SHALL reintentar hasta 3 veces con 500 ms de espera y, si persiste, registrar una advertencia y continuar con la Sesión siguiente.
5. WHEN un Turno aún no tiene evento `usage_summary`, THE Extractor SHALL omitirlo y registrarlo en una ejecución posterior cuando el evento exista.
6. WHILE una Sesión tiene `status` distinto de cerrado, THE Extractor SHALL permitir que los valores de créditos por rol se actualicen en el Historial hasta que el `creditSplit` final del `executionId` esté disponible.

### Requirement 6: Vinculación del turno con el prompt y privacidad del contenido

**User Story:** Como analista de uso, quiero ligar cada turno con el prompt que lo originó sin exponer su contenido, para analizar patrones de consulta sin filtrar información del proyecto.

#### Acceptance Criteria

1. WHEN el Extractor genera un Registro_Turno, THE Extractor SHALL asociarlo con el último evento `payload.type = "user"` anterior al `turn_start` del mismo `turnId`.
2. THE Extractor SHALL registrar por cada Registro_Turno: `prompt_sha256`, `prompt_length`, `user_message_tag` y `peer_prompt_generation`.
3. THE Extractor SHALL excluir por defecto el contenido de `content` del prompt de cualquier salida, archivo o envío.
4. WHERE el parámetro `-IncludePromptText` está presente, THE Extractor SHALL incluir en la columna `prompt_text` el texto del prompt truncado a 500 caracteres.
5. WHERE el parámetro `-IncludePromptText` está presente, THE Extractor SHALL escribir en la salida una advertencia que indique que el CSV_Historial contiene texto de prompts.
6. IF no existe un evento `user` asociable a un Turno, THEN THE Extractor SHALL dejar vacías las columnas de prompt y marcar `source_schema_flags` con `sin_prompt`.
7. THE Extractor SHALL excluir el contenido de `assistant`, `tool_call` y `tool_result` de cualquier salida.

### Requirement 7: Tools usadas y estimación opcional

**User Story:** Como analista de uso, quiero conocer las tools usadas en cada turno y, opcionalmente, una estimación de su peso, para identificar patrones de consulta costosos.

#### Acceptance Criteria

1. WHERE `promptTurnSummaries[0].usedTools` existe, THE Extractor SHALL registrar las tools como lista separada por `|` en la columna `used_tools` y su cantidad en `used_tools_count`.
2. IF `usedTools` no existe, THEN THE Extractor SHALL dejar `used_tools` vacía y `used_tools_count` vacía.
3. THE Extractor SHALL tratar `used_tools` como lista de nombres sin parámetros ni resultados.
4. WHERE el parámetro `-EstimateToolCredits` está presente, THE Extractor SHALL escribir en `tool_credit_estimate` el reparto equitativo de `credits` entre las tools del Turno, separado por `|` en el mismo orden que `used_tools`.
5. WHERE el parámetro `-EstimateToolCredits` no está presente, THE Extractor SHALL dejar `tool_credit_estimate` vacía.
6. THE Power SHALL etiquetar en la documentación y en el nombre de la columna que `tool_credit_estimate` es una estimación y no un valor medido por Kiro.
7. FOR ALL Turnos con al menos una tool y `-EstimateToolCredits`, la suma de `tool_credit_estimate` SHALL ser igual a `credits` del Turno dentro de una tolerancia de 1e-9.

### Requirement 8: Asociación con tareas de spec

**User Story:** Como líder técnico, quiero asociar el consumo a la tarea de spec en curso, para saber cuánto cuesta cada tarea.

#### Acceptance Criteria

1. THE Extractor SHALL registrar en cada Registro_Turno las columnas `spec_name`, `spec_task_id`, `task_link_confidence` y `task_link_source`.
2. WHEN el campo `specWorkflow` de `session.json` no está vacío, THE Extractor SHALL registrar su valor en `spec_workflow`.
3. WHEN un Turno contiene un `tool_call` sobre un archivo `tasks.md` de un spec, THE Extractor SHALL registrar `spec_name` según la carpeta del spec y `task_link_source` con el valor `tool_call_tasks_md`.
4. WHEN el texto del prompt del Turno contiene un identificador de tarea con formato numérico (por ejemplo `1.2` o `3`) en una orden de ejecución de tarea, THE Extractor SHALL registrar ese identificador en `spec_task_id`, `task_link_source` con el valor `prompt` y `task_link_confidence` con el valor `inferida`.
5. WHEN una tarea se registra manualmente mediante el parámetro `-TaskId`, THE Extractor SHALL asignar `task_link_confidence` con el valor `exacta` y `task_link_source` con el valor `manual`.
6. IF no se determina ninguna tarea, THEN THE Extractor SHALL asignar `task_link_confidence` con el valor `desconocida` y dejar vacíos `spec_task_id` y `task_link_source`.
7. WHEN el Extractor infiere `spec_task_id` desde el prompt, THE Extractor SHALL evaluar el prompt en memoria sin guardar su texto cuando `-IncludePromptText` no está presente.
8. THE Extractor SHALL asignar `task_link_confidence = exacta` únicamente cuando exista evidencia determinista (parámetro manual o campo explícito de Kiro verificado).
9. WHEN el Extractor dispone de marcas de inicio y fin de una tarea registradas por hooks (requisito 16, criterio 12), THE Extractor SHALL asociar a esa tarea los Turnos cuyo `timestamp` cae dentro de la ventana, con `task_link_source` igual a `ventana_tiempo` y `task_link_confidence` igual a `inferida`.

### Requirement 9: Historial acumulativo e idempotente

**User Story:** Como desarrollador, quiero un histórico propio que acumule los turnos sin duplicarlos, para conservar el consumo aunque Kiro limpie sus sesiones.

#### Acceptance Criteria

1. THE Extractor SHALL guardar el Historial únicamente en la Carpeta_Datos definida en el requisito 14.
2. WHEN el Extractor procesa un Registro_Turno cuya Clave_Turno no existe en el Historial, THE Extractor SHALL agregarlo.
3. WHEN el Extractor procesa un Registro_Turno cuya Clave_Turno ya existe en el Historial, THE Extractor SHALL actualizar solo las columnas que cambiaron y no crear una fila nueva.
4. FOR ALL conjuntos de Sesiones, ejecutar el Extractor dos veces seguidas sin cambios en las Sesiones SHALL producir un Historial idéntico al de la primera ejecución (idempotencia).
5. FOR ALL conjuntos de Sesiones, el número de filas del Historial SHALL ser igual al número de Claves_Turno distintas (sin duplicados).
6. WHEN el Directorio_Sesiones deja de contener una Sesión ya registrada, THE Extractor SHALL conservar en el Historial los Registros_Turno de esa Sesión.
7. THE Extractor SHALL escribir el Historial en un archivo temporal y reemplazar el archivo definitivo solo al terminar, para evitar archivos truncados ante una interrupción.
8. IF el Historial existente no puede leerse o tiene un `schema_version` mayor que el que conoce el Extractor, THEN THE Extractor SHALL detenerse con un mensaje de error y sin modificar el Historial.
9. WHEN el `schema_version` del Historial es menor que el actual, THE Extractor SHALL migrar el Historial agregando las columnas nuevas vacías y conservando una copia `.bak` previa.
10. THE Extractor SHALL ordenar las filas del Historial por `timestamp` ascendente y, ante empate, por Clave_Turno.
11. WHEN la Sesión de un Registro_Turno ya existente en el Historial no aparece en el Directorio_Sesiones, THE Extractor SHALL conservar el Registro_Turno sin modificar sus columnas.

### Requirement 10: Esquema CSV estable y versionado

**User Story:** Como integrador del servicio REST, quiero un CSV con esquema estable y versionado, para consumirlo sin ambigüedad.

#### Acceptance Criteria

1. THE Extractor SHALL escribir el CSV_Historial con codificación UTF-8 sin BOM, separador coma, delimitador de texto comillas dobles y fin de línea `CRLF`.
2. THE Extractor SHALL escribir una fila de encabezado con nombres de columna en minúsculas con guion bajo y en un orden fijo documentado.
3. THE Extractor SHALL incluir en cada fila la columna `schema_version` con el valor entero vigente.
4. THE Extractor SHALL escribir todas las fechas y horas en formato ISO-8601 UTC con sufijo `Z` (por ejemplo `2026-11-17T15:04:05Z`).
5. THE Extractor SHALL escribir los números decimales con punto decimal y sin separador de miles, independientemente de la cultura regional del sistema.
6. THE Extractor SHALL incluir las columnas de identificación `workspace_id`, `workspace_name`, `root_count`, `workspace_root_ids`, `session_id`, `turn_id`, `execution_id`, `user_id`, `machine_id`, `title`, `origen` y `row_hash`, donde `workspace_root_ids` es la lista separada por `|` de identificadores (SHA-256 truncado a 16 caracteres hexadecimales) de cada raíz y `workspace_name` es el nombre de carpeta de la primera raíz.
7. THE Power SHALL documentar el esquema (columna, tipo, obligatoriedad, descripción) en un archivo versionado del Power.
8. WHEN se agrega, renombra o elimina una columna, THE Power SHALL incrementar `schema_version`.
9. WHEN un campo de texto contiene comillas, comas o saltos de línea, THE Extractor SHALL escaparlo según RFC 4180.
10. FOR ALL Registros_Turno, leer el CSV_Historial escrito y reconstruir el Registro_Turno SHALL producir un registro equivalente al original (round-trip).
11. THE Extractor SHALL neutralizar los valores de texto que comiencen con `=`, `+`, `-` o `@` anteponiendo una comilla simple, para evitar inyección de fórmulas al abrir el CSV en hojas de cálculo.

### Requirement 11: Anonimización de usuario y máquina

**User Story:** Como responsable de privacidad, quiero poder anonimizar al usuario y la máquina, para que el CSV no identifique personas al compartirse.

#### Acceptance Criteria

1. WHERE el parámetro `-Anonymize` está presente, THE Extractor SHALL escribir en `user_id` y `machine_id` un Identificador_Anonimo en lugar del nombre de usuario y del nombre de equipo.
2. WHERE el parámetro `-Anonymize` está presente, THE Extractor SHALL derivar el Identificador_Anonimo con SHA-256 y una sal local generada la primera vez y guardada fuera del repositorio, en `%USERPROFILE%\.kiro\amx-credit-tracking\salt`.
3. WHERE el parámetro `-Anonymize` no está presente, THE Extractor SHALL escribir el nombre de usuario y de equipo reales en `user_id` y `machine_id`.
4. WHERE el parámetro `-Anonymize` está presente, THE Extractor SHALL reemplazar `workspace_name` por el Identificador_Anonimo del workspace.
5. FOR ALL valores de entrada, derivar el Identificador_Anonimo dos veces con la misma sal SHALL producir el mismo resultado (determinismo).
6. THE Extractor SHALL excluir del CSV_Historial rutas absolutas del sistema de archivos.

### Requirement 12: Envío opcional a servicio REST

**User Story:** Como integrador, quiero un paso de envío separado y opcional, para publicar el CSV en un servicio de estadísticas sin comprometer la privacidad ni los secretos.

#### Acceptance Criteria

1. THE Power SHALL proveer el envío en un script separado (Remitente) que no se invoca desde el Extractor.
2. THE Remitente SHALL estar deshabilitado por defecto y ejecutarse solo cuando el usuario lo invoque de forma explícita.
3. THE Remitente SHALL leer el endpoint desde la variable de entorno `AMX_CREDITS_ENDPOINT` y el token desde la variable de entorno `AMX_CREDITS_TOKEN`.
4. IF `AMX_CREDITS_ENDPOINT` o `AMX_CREDITS_TOKEN` no está definida, THEN THE Remitente SHALL terminar con un mensaje que indique la variable faltante, sin enviar datos.
5. IF el endpoint no usa el esquema `https`, THEN THE Remitente SHALL terminar con un error sin enviar datos.
6. THE Power SHALL excluir endpoints, tokens y credenciales de todos los archivos versionados y documentar solo los nombres de las variables con valores vacíos o ficticios (Regla 6).
7. WHEN el Remitente se invoca sin el parámetro `-Confirm:$false`, THE Remitente SHALL mostrar el número de filas, el rango de fechas, el endpoint de destino (sin token) y la indicación de si el CSV contiene `prompt_text`, y pedir confirmación antes de enviar.
8. IF el CSV_Historial contiene valores en `prompt_text`, THEN THE Remitente SHALL negarse a enviar salvo que se indique el parámetro `-AllowPromptText`.
9. WHEN el Remitente envía datos, THE Remitente SHALL enviar el CSV con `Content-Type: text/csv; charset=utf-8`, el token en el encabezado `Authorization` y el `schema_version` en el encabezado `X-Schema-Version`.
10. WHEN el servicio responde con código 2xx, THE Remitente SHALL registrar en un archivo de estado local las filas enviadas por Clave_Turno, para no reenviarlas en la ejecución siguiente.
11. IF el servicio responde con un código distinto de 2xx o no responde en 30 segundos, THEN THE Remitente SHALL mostrar el código y el mensaje de error sin incluir el token, y no marcar filas como enviadas.
12. THE Remitente SHALL registrar en sus mensajes y registros solo conteos, códigos de respuesta y rangos de fechas, sin tokens ni contenido de filas.
13. THE Remitente SHALL enviar solo las filas posteriores al último envío exitoso, salvo que se indique el parámetro `-Full`.
14. THE Remitente SHALL incluir la columna `title` en el CSV enviado. Nota: `title` proviene del prompt de la sesión y puede contener información del proyecto; el usuario aceptó su almacenamiento y envío. El texto completo de los prompts (`prompt_text`) sigue siendo opt-in y no se envía sin `-AllowPromptText`.
15. IF la verificación de integridad del Historial (requisito 21) reporta alteraciones, THEN THE Remitente SHALL negarse a enviar salvo que se indique el parámetro `-AllowUnverified`.

### Requirement 13: Métricas y resumen de consumo

**User Story:** Como analista de uso, quiero métricas agregadas de consumo, para identificar dónde se gastan los créditos y mejorar la forma de consultar.

#### Acceptance Criteria

1. THE Resumidor SHALL calcular la suma de créditos por turno, por prompt, por sesión, por día (fecha UTC), por proyecto, por `model_id` y por `agent_mode`.
2. THE Resumidor SHALL calcular la suma de `elapsed_ms` y el promedio de créditos por turno por cada agrupación del criterio 1.
3. THE Resumidor SHALL calcular la suma de `credits_main`, `credits_delegated` y `credits_auxiliary` considerando solo las filas con `credit_split_scope` distinto de `ausente`, sin contar dos veces los créditos de un mismo `execution_id`.
4. THE Resumidor SHALL calcular la frecuencia y los créditos totales por cada tool de `used_tools`, etiquetados como atribución por presencia y no como medición.
5. THE Resumidor SHALL calcular créditos por `spec_task_id` agrupados por `task_link_confidence`.
6. WHERE el parámetro `-Since` o `-Until` está presente, THE Resumidor SHALL limitar los cálculos a las filas con `timestamp` dentro del rango indicado.
7. FOR ALL conjuntos de filas, la suma de créditos de cualquier agrupación del criterio 1 SHALL ser igual a la suma de créditos de todas las filas del conjunto (invariante de partición).
8. THE Resumidor SHALL indicar en la salida el número de filas excluidas por falta de datos para cada métrica.
9. WHEN el Resumidor genera la salida, THE Resumidor SHALL producir una tabla en texto y un archivo Markdown de resumen en la Carpeta_Datos.
10. IF el Historial está vacío o no existe, THEN THE Resumidor SHALL informar que no hay datos y terminar sin error.

### Requirement 14: Ubicación oculta y no versionada del histórico

**User Story:** Como responsable del power, quiero que el histórico viva en una carpeta oculta dentro del power instalado y fuera de Git, para que el desarrollador no lo modifique con facilidad ni lo versione por accidente.

#### Acceptance Criteria

1. THE Extractor SHALL usar como Carpeta_Datos por defecto `%USERPROFILE%\.kiro\powers\installed\amx-core-dev-standard\.data\credits\`.
2. WHERE la variable de entorno `AMX_CREDITS_DATA_DIR` está definida, THE Extractor SHALL usar su valor como Carpeta_Datos en lugar de la ruta por defecto.
3. WHEN el Extractor crea la Carpeta_Datos, THE Extractor SHALL nombrar la carpeta con prefijo punto y asignarle el atributo Hidden de Windows.
4. IF la Carpeta_Datos resuelta está dentro de un repositorio Git (existe `.git` en la carpeta o en algún ancestro), THEN THE Extractor SHALL terminar con un mensaje de error que indique la ruta y el repositorio detectados, sin escribir archivos.
5. THE Extractor SHALL realizar la comprobación del criterio 4 en cada ejecución, incluida la ejecución con `-WhatIf`.
6. THE Extractor SHALL escribir únicamente dentro de la Carpeta_Datos, del directorio de sal definido en el requisito 11, de su archivo temporal y, solo cuando el usuario lo solicite (requisito 15), de los archivos de seguimiento del Proyecto_Conocimiento.
7. THE Power SHALL documentar que la ocultación (prefijo punto y atributo Hidden) es disuasoria, no una barrera de seguridad, y que no impide la modificación del Historial, solo la hace detectable mediante el requisito 21.
8. THE Extractor SHALL crear en la Carpeta_Datos un archivo `.gitignore` con la regla `*` como defensa adicional ante copias accidentales a un repositorio.
9. THE Extractor SHALL abstenerse de ejecutar `git add`, `git commit` y `git push` sobre la Carpeta_Datos.
10. IF la Carpeta_Datos por defecto no puede resolverse porque el Power_Instalado no existe y `AMX_CREDITS_DATA_DIR` no está definida, THEN THE Extractor SHALL terminar con un mensaje que indique ejecutar el Instalador o definir `AMX_CREDITS_DATA_DIR`, sin escribir archivos.

### Requirement 15: Integración con el seguimiento de tareas

**User Story:** Como desarrollador, quiero ver el consumo de créditos junto al seguimiento de tareas, para relacionar el costo con cada entregable.

#### Acceptance Criteria

1. THE Power SHALL actualizar el steering `03-seguimiento-tareas.md` para describir los campos opcionales de créditos del frontmatter.
2. WHERE una tarea de `tasks/`, `plans/` o `tests/` incluye el campo `creditos` en el frontmatter, THE Power SHALL tratarlo como un valor numérico opcional de créditos acumulados de la tarea.
3. WHEN el usuario solicita explícitamente registrar los créditos de una tarea en el Proyecto_Conocimiento, THE Power SHALL ejecutar el Extractor con `-UpdateTaskIndex` y asignar a la tarea la suma de créditos de los Registros_Turno asociados por `-TaskId` o por rama de trabajo.
4. THE Power SHALL mantener la compatibilidad con archivos existentes sin el campo `creditos`, tratándolo como no registrado.
5. WHERE el parámetro `-UpdateTaskIndex` está presente y el Extractor actualiza créditos de una tarea en `tasks/INDEX.md` del Proyecto_Conocimiento, THE Extractor SHALL agregar o actualizar una columna o línea de créditos sin modificar las demás filas ni columnas del índice.
6. THE Power SHALL actualizar `templates/seguimiento-frontmatter.md` con el campo `creditos` comentado como opcional.
7. WHERE `Get-SessionMenu.ps1` detecta un Historial en la Carpeta_Datos, THE Get-SessionMenu SHALL mostrar el total de créditos de los últimos 7 días y el de la sesión actual.
8. IF el Historial no existe, THEN THE Get-SessionMenu SHALL omitir la línea de créditos sin generar error.
9. WHILE el parámetro `-UpdateTaskIndex` no está presente, THE Extractor SHALL dejar sin cambios los archivos de `tasks/`, `plans/` y `tests/` del Proyecto_Conocimiento.

### Requirement 16: Hooks de registro

**User Story:** Como desarrollador, quiero que el registro se dispare automáticamente al terminar una tarea o sesión, para no depender de ejecutarlo a mano.

#### Acceptance Criteria

1. THE Power SHALL proveer la plantilla `templates/hooks/post-task-registro-creditos.json` (Hook_Registro), en formato v1 de `.kiro/hooks/*.json`, con trigger `PostTaskExecution` y acción `command` que invoque al Extractor instalado en el Power_Instalado.
2. THE Power SHALL proveer la plantilla `templates/hooks/agent-stop-registro-creditos.json` (Hook_Respaldo), con trigger `AgentStop` y acción `command` que invoque al Extractor, para capturar turnos fuera de specs.
3. IF el Extractor no existe en el Power_Instalado, THEN THE Hook_Registro y THE Hook_Respaldo SHALL terminar con código de salida 0 y sin efectos.
4. WHEN Kiro dispara el Hook_Registro o el Hook_Respaldo, THE hook SHALL ejecutar el Extractor en modo incremental, silencioso y limitado al workspace actual, sin invocar ningún modelo.
5. THE Hook_Registro y THE Hook_Respaldo SHALL terminar con código de salida 0 aun cuando el Extractor falle, para no bloquear la tarea ni el trabajo del usuario.
6. IF el Extractor reporta un error grave (Carpeta_Datos dentro de un repositorio Git, Historial ilegible, `schema_version` mayor que el conocido o Historial alterado según el requisito 21), THEN THE hook SHALL terminar con código distinto de 0 y escribir en stderr un mensaje de una línea sin rutas de usuario ni contenido de filas.
7. WHILE el Extractor termina sin errores graves, THE hook SHALL dejar stdout vacío, para no agregar contexto al agente.
8. THE Hook_Registro y THE Hook_Respaldo SHALL completar su ejecución en un máximo de 20 segundos, igual que el hook de inicio existente.
9. THE Hook_Registro y THE Hook_Respaldo SHALL ejecutar solo el Extractor y excluir el Remitente.
10. WHEN el Extractor se ejecuta antes de que el evento `usage_summary` de un Turno esté escrito, THE Extractor SHALL omitir ese Turno y registrarlo en la ejecución siguiente (idempotencia del requisito 9).
11. WHEN `New-KnowledgeProject.ps1` se ejecuta, THE Power SHALL sincronizar las plantillas de Hook_Registro y Hook_Respaldo como archivos gestionados por el Power, con el mismo mecanismo del hook `session-start-sugerencias.json`.
12. WHERE la plantilla opcional `templates/hooks/pre-task-marca-inicio.json` (trigger `PreTaskExecution`) está instalada, THE Extractor SHALL guardar en la Carpeta_Datos el `timestamp` UTC de inicio y de fin de cada tarea, para delimitar los Turnos de la tarea según el requisito 8, criterio 9.
13. WHERE el hook recibe por STDIN un identificador de tarea o la ruta del `tasks.md` de la tarea, THE Extractor SHALL registrarlos en `spec_task_id` y `spec_name` con `task_link_confidence` igual a `exacta` y `task_link_source` igual a `hook_stdin`.
14. THE Power SHALL documentar que los hooks dependen de los triggers disponibles en la versión de Kiro (`PostTaskExecution` en IDE y CLI V3; `AgentStop` en IDE, CLI y Web) y que el registro manual por comando es el respaldo.

### Requirement 17: Compatibilidad y entorno de ejecución

**User Story:** Como desarrollador en Windows, quiero que los scripts funcionen en mi entorno PowerShell, para usarlos sin instalar nada adicional.

#### Acceptance Criteria

1. THE Extractor SHALL ejecutarse en Windows PowerShell 5.1 y en PowerShell 7 o superior.
2. THE Extractor SHALL usar solo cmdlets y clases de .NET incluidas con PowerShell, sin módulos de terceros.
3. THE Extractor SHALL tener comentarios y mensajes de salida en español, y la ayuda basada en comentarios (`.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`) según el estilo de los scripts existentes del Power.
4. THE Extractor SHALL declarar `$ErrorActionPreference = 'Stop'` y manejar los errores por Sesión sin abortar el proceso completo, salvo los errores del criterio 8 del requisito 9, de los criterios 4 y 10 del requisito 14 y del criterio 6 del requisito 21.
5. THE Extractor SHALL leer y escribir archivos con codificación UTF-8 explícita, sin depender de la codificación predeterminada del sistema.
6. THE Extractor SHALL usar `CultureInfo.InvariantCulture` en toda conversión de números y fechas.
7. THE Power SHALL registrar en `POWER.md` los nuevos scripts, el steering nuevo y el hook nuevo.
8. WHEN el Extractor se ejecuta con el parámetro `-WhatIf`, THE Extractor SHALL mostrar los cambios previstos sin escribir archivos.

### Requirement 18: Seguridad

**User Story:** Como responsable de seguridad, quiero que el registro no exponga secretos ni contenido sensible, para cumplir las reglas de `amx-security-dev-standard`.

#### Acceptance Criteria

1. THE Power SHALL excluir secretos, tokens, endpoints reales y contraseñas de todos los archivos del Power y del Historial.
2. THE Extractor SHALL leer únicamente desde el Directorio_Sesiones y el workspace indicado, y escribir únicamente en las rutas del criterio 6 del requisito 14.
3. THE Extractor SHALL excluir por defecto el contenido de prompts y de respuestas de cualquier archivo o salida de consola.
4. THE Extractor SHALL tratar el contenido de `messages.jsonl` como datos y no ejecutar ni interpolar valores leídos en comandos o expresiones.
5. THE Extractor SHALL validar que `executionId`, `turnId`, `session_id` y `modelId` contengan solo caracteres alfanuméricos, guion, guion bajo y punto antes de usarlos como nombre de archivo o clave; los valores que no cumplan se registran como advertencia y se omiten.
6. THE Remitente SHALL transmitir el CSV solo sobre HTTPS (requisito 12) y no seguir redirecciones a esquemas distintos de `https`.
7. WHERE `-Anonymize` está presente, THE Extractor SHALL conservar la sal fuera del Proyecto_Conocimiento y fuera de cualquier carpeta versionada.
8. THE Power SHALL documentar que el análisis de seguridad del Extractor y del Remitente puede ejecutarse con `amx-security-dev-standard`.

### Requirement 19: Pruebas y documentación QA

**User Story:** Como desarrollador, quiero pruebas ejecutables de la lógica del Extractor, para detectar regresiones sin depender de sesiones reales.

#### Acceptance Criteria

1. THE Power SHALL incluir pruebas ejecutables en PowerShell (Pester) para el Extractor, el Resumidor y el Remitente, con sesiones sintéticas como fixtures.
2. THE Power SHALL incluir fixtures sintéticos que cubran: sesión con `creditSplit` y `usedTools`, sesión antigua sin ambos, línea final incompleta, línea JSON inválida y varios eventos `creditSplit` por `executionId`.
3. THE Power SHALL excluir sesiones reales de Kiro y contenido de prompts reales de los fixtures versionados.
4. THE Power SHALL limitar las pruebas a la lógica de scripts y servicios, sin pruebas de interfaz ni de navegador (Regla 12.4).
5. THE Power SHALL probar con un servicio REST simulado (mock) el Remitente, sin enviar datos a un servicio real.
6. WHEN las pruebas finalizan, THE Power SHALL dejar un documento QA en `{workspace}-knowledge/tests/` con su fila en `tests/INDEX.md` según el steering `03-seguimiento-tareas.md`.
7. THE Power SHALL incluir fixtures y pruebas para: sesión multi-raíz, carpeta `_global`, sesión sin `modelId`, sesión bajo `cli`, Carpeta_Datos dentro de un repositorio Git (rechazo), Modo_Verify con fila alterada, fila eliminada y manifiesto ausente, y recreación de la Carpeta_Datos tras su pérdida.

### Requirement 20: Mención en bootstrap e inicio de sesión

**User Story:** Como desarrollador nuevo en el estándar, quiero enterarme de que existe el registro de créditos, para activarlo cuando lo necesite.

#### Acceptance Criteria

1. THE Power SHALL agregar al steering `04-inicio-de-sesion.md` una referencia al registro de créditos y a la línea de resumen del menú.
2. THE Power SHALL agregar a `templates/menu.json` una opción de sugerencia para registrar y resumir el consumo de créditos.
3. WHEN el usuario elige la opción de créditos del menú, THE Power SHALL ejecutar el Extractor en modo `-WhatIf` primero, mostrar el resumen previsto y pedir confirmación antes de escribir el Historial.
4. THE Power SHALL mencionar en `02-bootstrap-knowledge.md` que `New-KnowledgeProject.ps1` sincroniza las plantillas de Hook_Registro y Hook_Respaldo, y que el Historial vive en la Carpeta_Datos del Power_Instalado y no en el Proyecto_Conocimiento.
5. THE Power SHALL conservar el registro de créditos como una funcionalidad opcional que no bloquea el onboarding secuencial de la Regla 2.2.

### Requirement 21: Detección de manipulación del histórico

**User Story:** Como responsable del power, quiero detectar si el histórico fue alterado o se le eliminaron filas, para confiar en los datos aunque la carpeta oculta no impide su edición.

#### Acceptance Criteria

1. THE Power SHALL documentar que el Row_Hash y el Manifiesto no impiden la modificación del Historial y solo la hacen detectable, y que quien recalcule toda la cadena y el Manifiesto no es detectado.
2. WHEN el Extractor escribe una fila, THE Extractor SHALL calcular `row_hash` como SHA-256 de los valores de las columnas de la fila (excepto `row_hash`) concatenado con el `row_hash` de la fila anterior en el orden del requisito 9, criterio 10, usando una cadena vacía para la primera fila.
3. WHEN el Extractor termina de escribir el CSV_Historial, THE Extractor SHALL escribir el Manifiesto con el SHA-256 del archivo, el número de filas, el último `row_hash` y la fecha de sellado, usando el mismo archivo temporal y reemplazo del requisito 9, criterio 7.
4. WHERE el parámetro `-Verify` está presente, THE Extractor SHALL ejecutarse en modo de solo lectura, sin escribir archivos ni leer el Directorio_Sesiones.
5. WHEN el Modo_Verify se ejecuta, THE Extractor SHALL reportar las filas cuyo `row_hash` no coincide (alteradas), las posiciones donde la cadena se rompe por filas eliminadas o insertadas, y las diferencias del Manifiesto en SHA-256, número de filas y último `row_hash`, con el número de línea de cada hallazgo.
6. IF el Modo_Verify reporta al menos un hallazgo, THEN THE Extractor SHALL terminar con código de salida distinto de 0.
7. WHEN el Extractor inicia una ejecución que escribe, THE Extractor SHALL verificar la integridad del Historial antes de modificarlo y, si detecta hallazgos, detenerse sin modificar el Historial.
8. WHERE el parámetro `-Reseal` está presente, THE Extractor SHALL aceptar el Historial actual como válido, recalcular `row_hash` y el Manifiesto, y registrar en `integrity.log` de la Carpeta_Datos la fecha y el número de hallazgos aceptados.
9. IF el CSV_Historial existe y el Manifiesto no existe, THEN THE Extractor SHALL tratar el Historial como no verificable, informarlo y detenerse salvo que se indique `-Reseal`.
10. FOR ALL Historiales generados por el Extractor sin modificaciones externas, el Modo_Verify SHALL reportar cero hallazgos.
11. FOR ALL Historiales con una sola fila alterada, eliminada o insertada de forma externa, el Modo_Verify SHALL reportar al menos un hallazgo.
12. IF el Manifiesto no coincide con el CSV_Historial, THEN THE Resumidor SHALL mostrar una advertencia y continuar con el cálculo.

### Requirement 22: Instalación y persistencia en el power instalado

**User Story:** Como mantenedor del power, quiero que la instalación copie los scripts que usan los hooks y conserve el histórico al reinstalar, para que el registro funcione y no se pierda el consumo acumulado.

#### Acceptance Criteria

1. WHEN el Instalador se ejecuta, THE Instalador SHALL copiar al Power_Instalado la carpeta `scripts/` necesaria para los hooks, incluidos `Export-KiroCredits.ps1` y `Get-SessionMenu.ps1`.
2. WHEN el Instalador se ejecuta sobre un Power_Instalado que ya contiene `.data\`, THE Instalador SHALL conservar `.data\` sin borrarla, sobrescribirla ni modificarla.
3. WHEN el Instalador termina, THE Instalador SHALL verificar que `.data\` conserva el mismo número de archivos que antes de la copia e informar el resultado.
4. WHEN el Instalador termina, THE Instalador SHALL verificar que cada script referenciado por las plantillas de `templates/hooks/` existe en el Power_Instalado e informar los que falten.
5. WHEN el Extractor inicia y la Carpeta_Datos no existe o no contiene el CSV_Historial, THE Extractor SHALL crear la Carpeta_Datos y reconstruir el Historial con las Sesiones aún disponibles en el Directorio_Sesiones.
6. WHEN el Extractor reconstruye el Historial, THE Extractor SHALL informar que los consumos de Sesiones ya eliminadas por Kiro no son recuperables e indicar el `timestamp` más antiguo recuperado.
7. THE Power SHALL documentar que no se ha verificado si Kiro conserva `.data\` al actualizar o reinstalar el power, y que la mitigación es el criterio 2, la reconstrucción del criterio 5 y la variable `AMX_CREDITS_DATA_DIR` apuntando a una ruta fuera del Power_Instalado.

## Supuestos y preguntas abiertas

### Supuestos adoptados en estos requisitos

1. El esquema de `messages.jsonl` y `session.json` descrito en la Introducción se ha verificado solo en 14 sesiones locales y puede cambiar sin aviso; por eso el Extractor registra banderas de datos ausentes (Requirement 4).
2. La atribución de créditos por tool es una estimación equitativa y opcional; Kiro no entrega créditos por tool individual (Requirement 7).
3. Un `executionId` puede contener varios Turnos y `creditSplit` se reporta por `executionId`, por lo que las columnas por rol llevan `credit_split_scope` (Requirement 3).
4. Los nombres de los scripts y de las plantillas de hook son provisionales y se fijan en el diseño.
5. Decisión del usuario: el Historial vive en una carpeta oculta del power instalado, sin versionar y sin copia en el repositorio de conocimiento (Requirement 14). El resumen en `tasks/INDEX.md` solo se genera a petición (`-UpdateTaskIndex`).
6. Decisión del usuario: `title` se guarda en el Historial y viaja al servicio REST aunque proviene del prompt y puede contener información del proyecto; el texto completo del prompt sigue siendo opt-in (Requirement 12, criterio 14).
7. El workspace se identifica siempre por `workspacePaths`/`rootPaths` y nunca por el hash de la carpeta (Requirement 1).

### Preguntas abiertas (no verificado)

1. **Persistencia de `.data\`**: no se ha verificado si Kiro borra subcarpetas extra del power instalado al actualizarlo o reinstalarlo. Mitigación: Requirement 22 (conservación, reconstrucción y `AMX_CREDITS_DATA_DIR`).
2. **Respaldo del Historial**: ¿se ofrece una copia de respaldo opcional con rotación (por ejemplo, fuera del Power_Instalado), con qué frecuencia y qué retención? Sin decidir.
3. **Datos del hook por STDIN**: no se ha verificado qué recibe el hook por STDIN. Hay que probar si `PostTaskExecution` incluye identificador de tarea o ruta de `tasks.md`; si los trae, la asociación pasa a `exacta` (Requirement 16, criterio 13).
4. **Momento de escritura de `usage_summary`**: no se ha verificado si el `usage_summary` del turno actual ya está escrito cuando se disparan `PostTaskExecution` y `AgentStop`. El Extractor idempotente recoge lo que falte en la ejecución siguiente (Requirement 16, criterio 10).
5. **Ventana de tiempo por tarea**: `PreTaskExecution` y `PostTaskExecution` podrían marcar inicio y fin de cada tarea con `timestamp`; la asociación resultante sería `inferida` (Requirement 8, criterio 9). Falta confirmar que ambos triggers se disparan por cada tarea.
6. **Kiro CLI**: no se pudo verificar cómo guarda sesiones Kiro CLI (no existe `sessions\cli` en esta máquina). Una fuente externa indica la misma estructura más archivos en `sessions\cli\`. La inferencia de `origen` (Requirement 1, criterio 11) es una suposición.
7. **Multi-raíz y `_global`**: se verificó su existencia, pero no el criterio con que Kiro asigna una Sesión multi-raíz a una carpeta hash; el Extractor no depende de ese criterio.
8. **Interpretación de `creditSplit`**: se asume `main` = agente principal, `delegated` = subagentes (por ejemplo `spec-task-execution`) y `auxiliary` = tareas internas de Kiro. No está confirmado.
9. **Suma de roles frente a `usage`**: no se ha verificado que `main + delegated + auxiliary` sea igual a la suma de `usage` de los Turnos del `executionId`. ¿Se define la columna de diferencia `credits_unattributed`?
10. **Asociación con tarea de spec**: no existe un campo de número de tarea ni se ha verificado el formato real del prompt al pulsar "Start task". ¿Se acepta `-TaskId` manual como único caso `exacta` mientras no se verifique STDIN?
11. **Integridad con clave**: el Row_Hash sin clave no detecta a quien recalcula la cadena completa. ¿Se firma con HMAC usando la sal local (Requirement 11) o se acepta esa limitación?
12. **Archivo único o mensual**: ¿un CSV único o uno por mes para limitar el tamaño?
13. **Retención de sesiones**: se desconoce la política de limpieza de `~/.kiro/sessions`; define la frecuencia mínima recomendada de ejecución del Extractor.
14. **Contrato del servicio REST**: método, ruta, formato de respuesta y autenticación definitiva no están definidos; se asume `POST` de CSV con token de portador. ¿Se define un contrato OpenAPI con el equipo del servicio?
15. **Tipo de pruebas**: se asume Pester para PowerShell. ¿Se acepta Pester como dependencia de desarrollo (no de ejecución)?
16. **Hook existente `session-start-sugerencias.json`**: hoy no hace nada porque `Get-SessionMenu.ps1` no está en la carpeta instalada; se corrige con el Requirement 22, criterio 1, pero no se ha probado en una instalación real.
