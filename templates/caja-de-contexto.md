## Caja de contexto

<!-- Regla 10.6. Obligatoria en MANTENIMIENTO, EVOLUCIÓN, MIGRACIÓN y NUEVO. Va al inicio del informe (tasks/) o del plan (plans/). -->

```yaml
folio:                    # solo MANTENIMIENTO (phpCollab), p. ej. 0211/26
modalidad:                # MANTENIMIENTO | EVOLUCION | MIGRACION | NUEVO
nivel:                    # L1 | L2 | L3 (Regla 18); lo propone el asistente tras el análisis
titulo: ""                # título original completo
descripcion: ""           # descripción principal de la tarea
criterios_aceptacion:
  - ""
no_modificar:             # "ninguno" si no aplica
  - ""
fronteras_seguridad:      # "ninguna" si no aplica
  - ""
```

## Registro de subida a master
<!-- Regla 18.4. Lo agrega el asistente al informe de tasks/ cuando el cambio se sube a master. -->
```yaml
subida_a_master:
  camino: ""                  # directo | rama-con-mr
  complejidad_detectada: ""   # si | no
  advertencia_emitida: ""     # si | no (obligatoria si hubo complejidad y se sube directo)
  nota: ""                    # p. ej. "Subido directo a master por aprobación del usuario, pese a ser una práctica no aconsejable"
```