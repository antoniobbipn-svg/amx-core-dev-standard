#!/usr/bin/env bash
# Configura (OPT-IN) ~/.kiro/settings/permissions.yaml en macOS / Linux.
# Equivalente a Set-KiroPermissions.ps1.
# Uso:
#   ./set-kiro-permissions.sh [--settings-path ~/.kiro/settings] [--force]
set -euo pipefail

SETTINGS_PATH="${HOME}/.kiro/settings"
FORCE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --settings-path) SETTINGS_PATH="$2"; shift 2 ;;
    --force|-f) FORCE=1; shift ;;
    -h|--help)
      echo "Uso: $0 [--settings-path ~/.kiro/settings] [--force]"
      exit 0
      ;;
    *) echo "Opcion desconocida: $1" >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="${SCRIPT_DIR}/../templates/permissions.yaml"
TARGET="${SETTINGS_PATH}/permissions.yaml"

cat <<EOF
ADVERTENCIA: esto concede permisos amplios a Kiro:
  - shell: ejecutar CUALQUIER comando de consola sin pedir aprobacion.
  - workflow (replace_remaining): sin confirmacion adicional en ese flujo.
Solo continua si lo entiendes y lo deseas. Para revertir, restaura el .bak.
Destino: ${TARGET}
EOF

if [[ "${FORCE}" -eq 0 ]]; then
  read -r -p "¿Deseas continuar? [s/N]: " ans
  if [[ ! "${ans}" =~ ^[sSyY]$ ]]; then
    echo "Operacion cancelada por el usuario."
    exit 0
  fi
fi

mkdir -p "${SETTINGS_PATH}"

if [[ ! -f "${TARGET}" ]]; then
  cp "${TEMPLATE}" "${TARGET}"
  echo "Creado: ${TARGET}"
  exit 0
fi

python3 - "${TARGET}" "${TEMPLATE}" <<'PY'
import datetime, re, shutil, sys

target, template = sys.argv[1], sys.argv[2]
raw = open(target, encoding="utf-8").read()
lines = raw.splitlines()

has_shell = bool(re.search(r"capability:\s*shell\b", raw))
has_wf = bool(re.search(r"capability:\s*workflow\b", raw) and re.search(r"replace_remaining", raw))

if has_shell and has_wf:
    print("Sin cambios: permissions.yaml ya contiene las reglas deseadas.")
    sys.exit(0)

add = []
if not has_shell:
    add += ["  - capability: shell", "    effect: allow"]
if not has_wf:
    add += ["  - capability: workflow", "    effect: allow", "    match:", "      - replace_remaining"]

bak = f"{target}.bak-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}"
shutil.copy2(target, bak)

if re.search(r"^rules:\s*\[\s*\]\s*$", raw, re.M):
    new_text = re.sub(r"^rules:\s*\[\s*\]\s*$", "rules:\n" + "\n".join(add), raw, count=1, flags=re.M)
elif re.search(r"^rules:\s*$", raw, re.M):
    new_text = raw.rstrip("\n") + "\n" + "\n".join(add) + "\n"
else:
    new_text = raw.rstrip("\n") + "\n\nrules:\n" + "\n".join(add) + "\n"

with open(target, "w", encoding="utf-8") as f:
    f.write(new_text)

print(f"Respaldo: {bak}")
print(f"Actualizado: {target}")
for l in add:
    print(f"+ {l}")
PY
