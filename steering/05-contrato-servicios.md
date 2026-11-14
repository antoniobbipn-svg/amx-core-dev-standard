---
inclusion: always
---

# Contrato operativo de servicios (puerto, health/alive, OpenAPI, pruebas de API)

Detalle de las Reglas 16 y 17 de `00-reglas-de-trabajo.md`. Aplica a **todo microservicio** (Java, Python, Node u otro) y, en lo que corresponda, a los **fronts**.

> **Nuevo vs existente:** en proyectos **NUEVOS** todo lo "obligatorio" aquí lo es. En proyectos **EXISTENTES** el asistente solo lo **sugiere** (nunca lo impone), igual que la Regla 15.

## 1. Puerto
- Todo microservicio se expone en el puerto **8080** (contenedor/pod). Si un servicio existente usa otro, se sugiere alinearlo; el cambio no se hace sin confirmación.

## 2. `/healthz` (liveness) — obligatorio, en la raíz
- Ruta **forzosamente en la raíz**: `GET /healthz` (nunca bajo el context-path ni bajo `/api`). Infraestructura lo valida con k8s y/o Prometheus para saber si el pod está vivo.
- Aplica también a fronts (ej. nginx/servidor estático con `location = /healthz`).
- Solo `GET`, sin autenticación, respuesta `200` y cuerpo mínimo (ej. `ok` o `{"status":"UP"}`).
- **Liveness puro:** NO consulta BD, colas ni servicios externos. Si lo hiciera, k8s reiniciaría los pods cada vez que caiga una dependencia.
- Debe quedar fuera de cualquier filtro de seguridad/autenticación y fuera del context-path.
- (Opcional) `GET /readyz` en la raíz para readiness; este sí puede validar dependencias.

### Cómo dejarlo en la raíz según el stack
Cuando el servicio tiene context-path, `/healthz` en la raíz requiere un paso adicional:

| Stack | Enfoque |
|---|---|
| **Spring Boot** con `server.servlet.context-path` | El context-path mueve todo. Opciones: (a) quitar el context-path del servicio y que el gateway/ingress haga el prefijo; (b) un `Filter`/`OncePerRequestFilter` registrado vía `FilterRegistrationBean` en el contexto raíz; (c) conector/`management.server.port` aparte solo si Infraestructura lo acepta. Actuator `/actuator/health/liveness` **no** cumple por sí solo la ruta raíz: exponerlo como `/healthz` con el filtro o un `@RestController` fuera del context-path. Excluir `/healthz` de Spring Security (`permitAll`/`web.ignoring`). |
| **Java EE / WAR en Tomcat/WildFly** | El context-path lo define el nombre del WAR. Un servlet en el contexto raíz (`ROOT.war`) o una regla del servidor/proxy que atienda `/healthz`. |
| **Python (FastAPI/Flask/Django)** | Ruta `GET /healthz` en la app montada en `/`; si hay `root_path`/prefijo, declarar la ruta en la app principal y no en el router con prefijo. |
| **Node (Express/Nest)** | Registrar `app.get('/healthz', ...)` antes de los routers con prefijo y antes del middleware de auth. Nest: controller sin prefijo global o `setGlobalPrefix(..., { exclude: ['healthz'] })`. |
| **Front (Angular/React/estático)** | `location = /healthz { return 200 'ok'; }` en nginx (o archivo estático `healthz` con 200). |

> Si el stack no está en la tabla, documentar en el steering de arquitectura (sección Gotchas) cómo se resolvió.

## 3. `/alive` — recomendado, bajo el contexto del servicio
- `GET {context}/alive` (mismo contexto en el que ya se exponen los servicios), para validar rápidamente por dominio público que el servicio está arriba (el `/healthz` normalmente no se expone).
- **Solo `GET`** (no exponer otros métodos). Sin autenticación; el gateway debe dejarlo pasar sin token.
- Devuelve siempre `200` con JSON mínimo:
  ```json
  { "status": "UP", "service": "<nombre>", "version": "<versión del build>", "buildTime": "<ISO-8601, si existe>", "commit": "<hash corto, si existe>" }
  ```
- La versión sale del build (`pom.xml`/`build.gradle`, `package.json`, `pyproject.toml`, `git describe`), nunca hardcodeada a mano.
- **No exponer** hostnames, IPs, rutas internas, variables de entorno, estado de BD/dependencias ni versiones de librerías (es un endpoint público: ver power `amx-security-dev-standard`).

## 4. OpenAPI / Swagger (microservicios REST)
Se trabaja **después** de que el steering de arquitectura deje de ser semilla (el menú de inicio lo sugiere con la condición `arquitecturaPoblada`).

1. **Inventario:** del steering de arquitectura, listar los microservicios REST.
2. **Detección por servicio:** `springdoc-openapi`/`swagger-core`, FastAPI (integrado), `swagger-jsdoc`/`@nestjs/swagger`, o archivos `openapi.yaml|json` / `swagger.yaml|json`.
3. **Diagnóstico:** `completo` / `incompleto` / `ausente`. Un contrato está completo si cada endpoint tiene: método y ruta, parámetros, request body con schema, respuestas por código (2xx/4xx/5xx) con schema, esquema de seguridad y al menos un ejemplo.
4. **Propuesta:** completar o generar. Prioridad **code-first** (anotaciones/librería del stack, para que no se desfase); si no es viable, **derivarlo leyendo los controladores/rutas**. Debe incluir `/alive` (y `/healthz` documentado como no público).
5. **Ubicación:** la spec vive en el **repo del servicio** (`openapi.yaml` o la ruta que sirva la librería). En `{workspace}-knowledge/docs/<proyecto>/api/` queda una referencia/copia versionada y un resumen de flujos.
6. **Swagger UI:** no se habilita en PRODUCCIÓN; en DEV/LOCAL puede quedar activo.
7. Cualquier cambio de código para generar la spec requiere la aprobación de la Regla 2.

## 5. Casos de prueba de API reutilizables (extiende la Regla 12)
Fuente de verdad: el OpenAPI del servicio. De él se generan, **por proyecto**, en `{workspace}-knowledge/tests/api/<proyecto>/`:

| Archivo | Para quién | Contenido |
|---|---|---|
| `collection.postman.json` | Postman / Newman / agente | Colección **Postman v2.1**, carpetas por flujo, un request por endpoint |
| `env.template.postman.json` | Postman | Environment con placeholders: `BASE_URL`, `USER`, `PASSWORD`, `TOKEN`. **Sin valores reales** (Regla 6) |
| `flujos.md` | Agente, soporte, Infraestructura | Los mismos flujos como **curls individuales** y **encadenados** (Regla 12.2), con diagrama Mermaid de secuencia |

- **Flujos encadenados** (login → token → servicio N): el request de login incluye un script `pm.collectionVariables.set('TOKEN', pm.response.json().<campo>)` y los siguientes usan `Authorization: Bearer {{TOKEN}}`. En `flujos.md` debe quedar explícito qué dato de cada respuesta alimenta al siguiente (ej. `TOKEN=$(curl ... | jq -r .token)`).
- Siempre parametrizar `{{BASE_URL}}`; nunca `localhost` fijo como único valor ni credenciales reales.
- Cada flujo documenta: precondiciones, orden, datos de entrada, respuesta esperada y casos de error.
- Estos archivos llevan frontmatter de seguimiento y fila en `tests/INDEX.md` (steering 03) cuando son `.md`. El JSON de Postman se referencia desde el `.md`.
- **Ejecución por el asistente:** solo contra **LOCAL/DEV**, con confirmación (Regla 2); contra QA/UAT/STAGING/PRODUCCIÓN solo lecturas (`GET`) y con confirmación explícita. Si hay Node disponible puede usarse `newman run`; si no, los curls en PowerShell (`curl.exe`, Regla 9).
- Siguen siendo pruebas **a nivel de servicios** (Regla 12.4): nada de automatización de navegador.
