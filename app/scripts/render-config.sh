#!/usr/bin/env bash
set -euo pipefail

DATA_ROOT="/mnt/data"
CONFIG_ENV="${DATA_ROOT}/config/.env"
HERMES_DIR="${DATA_ROOT}/hermes"
HERMES_ENV="${HERMES_DIR}/.env"
HERMES_CONFIG="${HERMES_DIR}/config.yaml"

mkdir -p "${DATA_ROOT}/config" "${HERMES_DIR}"

if [[ -f "${CONFIG_ENV}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG_ENV}"
  set +a
fi

TS_FQDN="${NEW_TS_FQDN:-${TS_FQDN:-localhost}}"
TZ="${NEW_TZ:-${TZ:-UTC}}"
SNOWFLAKE_TOKEN="${NEW_SNOWFLAKE_TOKEN:-${SNOWFLAKE_TOKEN:-}}"
SNOWFLAKE_AI_GATEWAY_URL="${NEW_SNOWFLAKE_AI_GATEWAY_URL:-${SNOWFLAKE_AI_GATEWAY_URL:-}}"
SNOWFLAKE_MODEL="${NEW_SNOWFLAKE_MODEL:-${SNOWFLAKE_MODEL:-}}"
N8N_ENCRYPTION_KEY="${NEW_N8N_ENCRYPTION_KEY:-${N8N_ENCRYPTION_KEY:-}}"
HERMES_API_KEY="${NEW_HERMES_API_KEY:-${HERMES_API_KEY:-}}"
HERMES_DASHBOARD_SESSION_TOKEN="${NEW_HERMES_DASHBOARD_SESSION_TOKEN:-${HERMES_DASHBOARD_SESSION_TOKEN:-}}"
HERMES_IMAGE_TAG="${NEW_HERMES_IMAGE_TAG:-${HERMES_IMAGE_TAG:-latest}}"
N8N_IMAGE_TAG="${NEW_N8N_IMAGE_TAG:-${N8N_IMAGE_TAG:-latest}}"

if [[ -z "${HERMES_DASHBOARD_SESSION_TOKEN}" ]]; then
  HERMES_DASHBOARD_SESSION_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi
if [[ -z "${HERMES_API_KEY}" ]]; then
  HERMES_API_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi
if [[ -z "${N8N_ENCRYPTION_KEY}" ]]; then
  N8N_ENCRYPTION_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi

export TS_FQDN TZ SNOWFLAKE_TOKEN SNOWFLAKE_AI_GATEWAY_URL SNOWFLAKE_MODEL
export N8N_ENCRYPTION_KEY HERMES_API_KEY HERMES_DASHBOARD_SESSION_TOKEN
export HERMES_IMAGE_TAG N8N_IMAGE_TAG CONFIG_ENV HERMES_ENV HERMES_CONFIG

python3 - <<'PYENV'
import os
import shlex
from pathlib import Path

def write_env(path, values):
    lines = []
    for key, value in values:
        clean = value.replace("\r", "").replace("\n", "")
        lines.append(f"{key}={shlex.quote(clean)}")
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(path)

write_env(Path(os.environ["CONFIG_ENV"]), [
    ("TS_FQDN", os.environ["TS_FQDN"]),
    ("TZ", os.environ["TZ"]),
    ("SNOWFLAKE_TOKEN", os.environ["SNOWFLAKE_TOKEN"]),
    ("SNOWFLAKE_AI_GATEWAY_URL", os.environ["SNOWFLAKE_AI_GATEWAY_URL"]),
    ("SNOWFLAKE_MODEL", os.environ["SNOWFLAKE_MODEL"]),
    ("N8N_ENCRYPTION_KEY", os.environ["N8N_ENCRYPTION_KEY"]),
    ("HERMES_API_KEY", os.environ["HERMES_API_KEY"]),
    ("HERMES_DASHBOARD_SESSION_TOKEN", os.environ["HERMES_DASHBOARD_SESSION_TOKEN"]),
    ("HERMES_IMAGE_TAG", os.environ["HERMES_IMAGE_TAG"]),
    ("N8N_IMAGE_TAG", os.environ["N8N_IMAGE_TAG"]),
])
write_env(Path(os.environ["HERMES_ENV"]), [
    ("SNOWFLAKE_TOKEN", os.environ["SNOWFLAKE_TOKEN"]),
    ("API_SERVER_ENABLED", "true"),
    ("API_SERVER_HOST", "0.0.0.0"),
    ("API_SERVER_PORT", "8642"),
    ("API_SERVER_KEY", os.environ["HERMES_API_KEY"]),
    ("HERMES_DASHBOARD", "true"),
    ("HERMES_DASHBOARD_SESSION_TOKEN", os.environ["HERMES_DASHBOARD_SESSION_TOKEN"]),
    ("HERMES_DASHBOARD_PUBLIC_URL", f"https://{os.environ['TS_FQDN']}"),
])
PYENV

if [[ -n "${SNOWFLAKE_TOKEN}" && -n "${SNOWFLAKE_AI_GATEWAY_URL}" && -n "${SNOWFLAKE_MODEL}" ]]; then
  python3 - <<'PYCFG'
import os
from pathlib import Path
import yaml

path = Path(os.environ["HERMES_CONFIG"])
data = {}
if path.exists():
    loaded = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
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
tmp.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")
os.chmod(tmp, 0o600)
tmp.replace(path)
PYCFG
  chown 1000:1000 "${HERMES_CONFIG}"
  chmod 0600 "${HERMES_CONFIG}"
else
  echo "[render-config] Snowflake provider not configured yet; waiting for secure sync-config."
fi

chown 1000:1000 "${HERMES_ENV}"
chmod 0600 "${CONFIG_ENV}" "${HERMES_ENV}"
echo "[render-config] Updated persistent configuration cleanly."
