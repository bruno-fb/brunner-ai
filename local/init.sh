#!/usr/bin/env bash
set -euo pipefail

# Initializes or syncs the local All-in-Docker AI Lab environment.
# - Creates local/data/{hermes,n8n,tailscale} (gitignored)
# - Copies local/.env.example -> local/.env if missing and generates random secrets
# - Writes local/data/hermes/.env and updates local/data/hermes/config.yaml
#   without clobbering existing custom Hermes settings.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
EXAMPLE_FILE="${SCRIPT_DIR}/.env.example"
DATA_DIR="${SCRIPT_DIR}/data"
HERMES_DIR="${DATA_DIR}/hermes"
N8N_DIR="${DATA_DIR}/n8n"
TS_DIR="${DATA_DIR}/tailscale"

gen_hex() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32
  else
    LC_ALL=C tr -dc 'a-f0-9' </dev/urandom | head -c 64
  fi
}

gen_token() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 32 | tr '+/' '-_' | tr -d '='
  else
    LC_ALL=C tr -dc 'A-Za-z0-9_-' </dev/urandom | head -c 43
  fi
}

mkdir -p "${HERMES_DIR}" "${N8N_DIR}" "${TS_DIR}"

if [[ ! -f "${ENV_FILE}" ]]; then
  cp "${EXAMPLE_FILE}" "${ENV_FILE}"
  chmod 600 "${ENV_FILE}"
  echo "[init] Created ${ENV_FILE} from .env.example"
fi

# Populate missing random secrets in local/.env in-place.
set_if_empty() {
  local key="$1"
  local val="$2"
  if grep -qE "^${key}=$" "${ENV_FILE}"; then
    local tmp
    tmp="$(mktemp)"
    awk -v k="${key}" -v v="${val}" '
      $0 == k "=" { print k "=" v; next }
      { print }
    ' "${ENV_FILE}" > "${tmp}"
    mv "${tmp}" "${ENV_FILE}"
    chmod 600 "${ENV_FILE}"
    echo "[init] Generated ${key} in local/.env"
  fi
}

set_if_empty "N8N_ENCRYPTION_KEY" "$(gen_hex)"
set_if_empty "HERMES_API_KEY" "$(gen_hex)"
set_if_empty "HERMES_DASHBOARD_SESSION_TOKEN" "$(gen_token)"

# Load values from local/.env safely (without executing arbitrary shell syntax).
read_env_val() {
  local key="$1"
  local default="${2:-}"
  local line
  line="$(grep -E "^${key}=" "${ENV_FILE}" | tail -n 1 || true)"
  if [[ -n "${line}" ]]; then
    printf '%s' "${line#*=}"
  else
    printf '%s' "${default}"
  fi
}

SNOWFLAKE_TOKEN="$(read_env_val SNOWFLAKE_TOKEN "")"
SNOWFLAKE_AI_GATEWAY_URL="$(read_env_val SNOWFLAKE_AI_GATEWAY_URL "")"
SNOWFLAKE_MODEL="$(read_env_val SNOWFLAKE_MODEL "")"
HERMES_API_KEY="$(read_env_val HERMES_API_KEY "")"
HERMES_DASHBOARD_SESSION_TOKEN="$(read_env_val HERMES_DASHBOARD_SESSION_TOKEN "")"
HERMES_DASHBOARD_PUBLIC_URL="$(read_env_val HERMES_DASHBOARD_PUBLIC_URL "http://localhost:9119")"

# Write local/data/hermes/.env
cat > "${HERMES_DIR}/.env" <<EOF
SNOWFLAKE_TOKEN=${SNOWFLAKE_TOKEN}
API_SERVER_ENABLED=true
API_SERVER_HOST=0.0.0.0
API_SERVER_PORT=8642
API_SERVER_KEY=${HERMES_API_KEY}
HERMES_DASHBOARD=true
HERMES_DASHBOARD_SESSION_TOKEN=${HERMES_DASHBOARD_SESSION_TOKEN}
HERMES_DASHBOARD_PUBLIC_URL=${HERMES_DASHBOARD_PUBLIC_URL}
EOF
chmod 600 "${HERMES_DIR}/.env"

# Configure Hermes' documented custom OpenAI-compatible provider.
# Snowflake's gateway Chat Completions endpoint serves non-Claude models.
# Claude uses the separate Anthropic Messages API and is not selected here.
if [[ -z "${SNOWFLAKE_AI_GATEWAY_URL}" || -z "${SNOWFLAKE_MODEL}" || -z "${SNOWFLAKE_TOKEN}" ]]; then
  echo "[init] Set SNOWFLAKE_AI_GATEWAY_URL, SNOWFLAKE_MODEL and SNOWFLAKE_TOKEN in local/.env."
  echo "[init] The gateway URL must be the exact base_url from DESCRIBE AI GATEWAY SNOWFLAKE."
else
  export HERMES_DIR SNOWFLAKE_AI_GATEWAY_URL SNOWFLAKE_MODEL
  python3 - <<'PYCFG'
import os
from pathlib import Path
try:
    import yaml
except ImportError as exc:
    raise SystemExit("PyYAML is required to write Hermes config safely; install python3-yaml.") from exc
path = Path(os.environ["HERMES_DIR"]) / "config.yaml"
data = {}
if path.exists():
    loaded = yaml.safe_load(path.read_text()) or {}
    if isinstance(loaded, dict):
        data = loaded
providers = data.get("custom_providers")
if not isinstance(providers, list):
    providers = []
providers = [p for p in providers if not isinstance(p, dict) or p.get("name") != "snowflake-cortex"]
providers.append({
    "name": "snowflake-cortex",
    "base_url": os.environ["SNOWFLAKE_AI_GATEWAY_URL"].rstrip("/") + "/v1",
    "key_env": "SNOWFLAKE_TOKEN",
    "api_mode": "chat_completions",
})
data["custom_providers"] = providers
model = data.get("model") if isinstance(data.get("model"), dict) else {}
model["provider"] = "custom:snowflake-cortex"
model["default"] = os.environ["SNOWFLAKE_MODEL"]
data["model"] = model
tmp = path.with_suffix(".yaml.tmp")
tmp.write_text(yaml.safe_dump(data, sort_keys=False))
tmp.replace(path)
path.chmod(0o600)
PYCFG
fi

echo ""
echo "[init] Local AI Lab is ready!"
if [[ -z "${SNOWFLAKE_TOKEN}" || -z "${SNOWFLAKE_AI_GATEWAY_URL}" || -z "${SNOWFLAKE_MODEL}" ]]; then
  echo "  -> Configure Snowflake Cortex in local/.env and re-run ./init.sh"
fi
echo "  -> Localhost mode : cd local && docker compose up -d"
echo "  -> Tailscale mode : cd local && docker compose --profile tailscale up -d"
