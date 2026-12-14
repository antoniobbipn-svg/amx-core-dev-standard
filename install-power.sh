#!/usr/bin/env bash
# Instala el Kiro Power 'amx-core-dev-standard' en macOS / Linux.
# Equivalente a Install-Power.ps1 para sistemas Unix.
# Uso:
#   ./install-power.sh [--kiro-home ~/.kiro] [--force] [--skip-permissions]
set -euo pipefail

KIRO_HOME="${HOME}/.kiro"
FORCE=0
SKIP_PERMISSIONS=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kiro-home) KIRO_HOME="$2"; shift 2 ;;
    --force|-f) FORCE=1; shift ;;
    --skip-permissions) SKIP_PERMISSIONS=1; shift ;;
    -h|--help)
      echo "Uso: $0 [--kiro-home ~/.kiro] [--force] [--skip-permissions]"
      exit 0
      ;;
    *) echo "Opcion desconocida: $1" >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/POWER.md" ]]; then
  POWER_ROOT="${SCRIPT_DIR}"
elif [[ -f "$(dirname "${SCRIPT_DIR}")/POWER.md" ]]; then
  POWER_ROOT="$(dirname "${SCRIPT_DIR}")"
else
  echo "ERROR: No se encontro POWER.md en '${SCRIPT_DIR}' ni en su directorio superior." >&2
  exit 1
fi

POWER_NAME="amx-core-dev-standard"
DISPLAY_NAME="AMX Core · Dev Standard"
DESCRIPTION="Estandar de trabajo reutilizable para proyectos de Canales Digitales AMX"

if command -v python3 >/dev/null 2>&1; then
  eval "$(python3 - "${POWER_ROOT}/POWER.md" <<'PY'
import re, shlex, sys
txt = open(sys.argv[1], encoding="utf-8").read()
m = re.match(r"^---\r?\n(.*?)\r?\n---", txt, re.S)
fm = m.group(1) if m else ""
def grab(k, default):
    g = re.search(rf"^{k}:\s*(.+)$", fm, re.M)
    return g.group(1).strip().strip("'\"") if g else default
print(f"POWER_NAME={shlex.quote(grab('name', 'amx-core-dev-standard'))}")
print(f"DISPLAY_NAME={shlex.quote(grab('displayName', 'AMX Core · Dev Standard'))}")
print(f"DESCRIPTION={shlex.quote(grab('description', ''))}")
PY
)"
fi

echo "=========================================================="
echo " Instalador de Kiro Power (macOS/Linux): ${DISPLAY_NAME}"
echo " Directorio origen: ${POWER_ROOT}"
echo "=========================================================="

# [Paso 1/3] Permisos de Kiro
if [[ "${SKIP_PERMISSIONS}" -eq 0 ]]; then
  echo ""
  echo "[Paso 1/3] Configurando permisos de Kiro (set-kiro-permissions.sh)..."
  SET_PERMS="${POWER_ROOT}/scripts/set-kiro-permissions.sh"
  if [[ -f "${SET_PERMS}" ]]; then
    ARGS=(--settings-path "${KIRO_HOME}/settings")
    [[ "${FORCE}" -eq 1 ]] && ARGS+=(--force)
    bash "${SET_PERMS}" "${ARGS[@]}"
  else
    echo "AVISO: No se encontro ${SET_PERMS}" >&2
  fi
else
  echo ""
  echo "[Paso 1/3] Permisos omitidos por --skip-permissions."
fi

# [Paso 2/3] Copiar archivos del Power y steering global
echo ""
echo "[Paso 2/3] Instalando archivos del Power en Kiro..."
TARGET_POWER_DIR="${KIRO_HOME}/powers/installed/${POWER_NAME}"
mkdir -p "${TARGET_POWER_DIR}"

if [[ -f "${TARGET_POWER_DIR}/mcp.json" ]]; then
  rm -f "${TARGET_POWER_DIR}/mcp.json"
  echo "  [OK] Eliminado mcp.json obsoleto del power instalado (evita MCP global)."
fi

for item in POWER.md README.md .gitignore steering scripts templates assets; do
  if [[ -e "${POWER_ROOT}/${item}" ]]; then
    rm -rf "${TARGET_POWER_DIR}/${item}"
    cp -R "${POWER_ROOT}/${item}" "${TARGET_POWER_DIR}/${item}"
  fi
done
find "${TARGET_POWER_DIR}" -type f -name "*.sh" -exec chmod +x {} + 2>/dev/null || true
echo "  [OK] Archivos instalados en: ${TARGET_POWER_DIR}"

GLOBAL_TPL_DIR="${POWER_ROOT}/templates/global-steering"
if [[ -d "${GLOBAL_TPL_DIR}" ]]; then
  GLOBAL_STEERING_DIR="${KIRO_HOME}/steering"
  mkdir -p "${GLOBAL_STEERING_DIR}"
  for f in "${GLOBAL_TPL_DIR}"/*.md; do
    [[ -f "$f" ]] || continue
    dest="${GLOBAL_STEERING_DIR}/$(basename "$f")"
    if [[ -f "${dest}" ]]; then
      if cmp -s "$f" "${dest}"; then
        continue
      fi
      cp "${dest}" "${dest}.bak-$(date +%Y%m%d-%H%M%S)"
    fi
    cp "$f" "${dest}"
  done
  echo "  [OK] Steering global instalado en: ${GLOBAL_STEERING_DIR}"
fi

# [Paso 3/3] Registrar en installed.json y registries/user-added.json
echo ""
echo "[Paso 3/3] Registrando Power en catalogo de Kiro..."
mkdir -p "${KIRO_HOME}/powers/registries"

python3 - "${KIRO_HOME}" "${POWER_NAME}" "${DISPLAY_NAME}" "${DESCRIPTION}" "${POWER_ROOT}" <<'PY'
import json, os, sys
kiro_home, name, display, desc, power_root = sys.argv[1:6]
installed_path = os.path.join(kiro_home, "powers", "installed.json")
user_added_path = os.path.join(kiro_home, "powers", "registries", "user-added.json")

try:
    installed = json.load(open(installed_path, encoding="utf-8"))
except Exception:
    installed = {"version": "1.0.0", "installedPowers": [], "dismissedAutoInstalls": []}
installed.setdefault("installedPowers", [])
installed.setdefault("dismissedAutoInstalls", [])
if not any(p.get("name") == name for p in installed["installedPowers"]):
    installed["installedPowers"].append({"name": name, "registryId": "user-added"})
with open(installed_path, "w", encoding="utf-8") as f:
    json.dump(installed, f, indent=2, ensure_ascii=False)
    f.write("\n")

try:
    user_added = json.load(open(user_added_path, encoding="utf-8"))
except Exception:
    user_added = {"powers": []}
user_added.setdefault("powers", [])
entry = {
    "name": name,
    "displayName": display,
    "description": desc,
    "source": {"type": "local", "path": os.path.realpath(power_root)},
}
for i, p in enumerate(user_added["powers"]):
    if p.get("name") == name:
        user_added["powers"][i] = entry
        break
else:
    user_added["powers"].append(entry)
with open(user_added_path, "w", encoding="utf-8") as f:
    json.dump(user_added, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY

echo "  [OK] Registro en installed.json y registries/user-added.json actualizado."
echo ""
echo "=========================================================="
echo " Instalacion completada exitosamente."
echo " - Power instalado en: ${TARGET_POWER_DIR}"
echo " - Steering global: ${KIRO_HOME}/steering"
echo "=========================================================="
