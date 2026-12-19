#!/usr/bin/env bash
set -euo pipefail

# Safely renders /mnt/data/config/.env, /mnt/data/hermes/.env, and updates
# /mnt/data/hermes/config.yaml without clobbering existing user customizations
# or previously persisted secrets on the 75 GB data volume.

DATA_ROOT="/mnt/data"
CONFIG_ENV="${DATA_ROOT}/config/.env"
HERMES_DIR="${DATA_ROOT}/hermes"
HERMES_ENV="${HERMES_DIR}/.env"
HERMES_CONFIG="${HERMES_DIR}/config.yaml"

mkdir -p "${DATA_ROOT}/config" "${HERMES_DIR}"

# Load existing persisted config first as defaults so updates are non-destructive.
if [[ -f "${CONFIG_ENV}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${CONFIG_ENV}"
  set +a
fi

# Incoming NEW_* env vars override existing values when provided (non-empty).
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

# Auto-generate persistent tokens if not supplied and not already on disk.
if [[ -z "${HERMES_DASHBOARD_SESSION_TOKEN}" ]]; then
  HERMES_DASHBOARD_SESSION_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi
if [[ -z "${HERMES_API_KEY}" ]]; then
  HERMES_API_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi
if [[ -z "${N8N_ENCRYPTION_KEY}" ]]; then
  N8N_ENCRYPTION_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi

export TS_FQDN TZ SNOWFLAKE_TOKEN SNOWFLAKE_AI_GATEWAY_URL SNOWFLAKE_MODEL N8N_ENCRYPTION_KEY
export HERMES_API_KEY HERMES_DASHBOARD_SESSION_TOKEN HERMES_IMAGE_TAG N8N_IMAGE_TAG
export CONFIG_ENV HERMES_ENV HERMES_CONFIG

python3 - <<'PY'
import os
from pathlib import Path

def write_env_file(path: Path, pairs: list[tuple[str, str]], mode: int = 0o600) -> None:
    lines = []
    for k, v in pairs:
        # Compose .env supports simple KEY=VALUE without quotes unless whitespace exists;
        # strip newlines to guarantee valid syntax.
        clean = v.replace("\r", "").replace("\n", "")
        lines.append(f"{k}={clean}")
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(tmp, mode)
    tmp.replace(path)

config_env = Path(os.environ["CONFIG_ENV"])
hermes_env = Path(os.environ["HERMES_ENV"])
hermes_cfg = Path(os.environ["HERMES_CONFIG"])

write_env_file(
    config_env,
    [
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
    ],
)

write_env_file(
    hermes_env,
    [
        ("SNOWFLAKE_TOKEN", os.environ["SNOWFLAKE_TOKEN"]),
        ("API_SERVER_ENABLED", "true"),
        ("API_SERVER_HOST", "0.0.0.0"),
        ("API_SERVER_PORT", "8642"),
        ("API_SERVER_KEY", os.environ["HERMES_API_KEY"]),
        ("HERMES_DASHBOARD", "true"),
        ("HERMES_DASHBOARD_SESSION_TOKEN", os.environ["HERMES_DASHBOARD_SESSION_TOKEN"]),
        ("HERMES_DASHBOARD_PUBLIC_URL", f"https://{os.environ['TS_FQDN']}"),
    ],
)

# Update model.provider & model.default in config.yaml while preserving any
# custom user sections (tools, memory, skills, gateways, etc.).
model_slug = os.environ["SNOWFLAKE_MODEL"]
gateway_url = os.environ["SNOWFLAKE_AI_GATEWAY_URL"].rstrip("/") + "/v1"
try:
    import yaml  # installed with cloud-init on Ubuntu 24.04

    data = {}
    if hermes_cfg.exists():
        loaded = yaml.safe_load(hermes_cfg.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            data = loaded
    model_section = data.get("model")
    if not isinstance(model_section, dict):
        model_section = {}
    model_section["provider"] = "custom:snowflake-cortex"
    model_section["default"] = model_slug
    providers = data.get("custom_providers")
    if not isinstance(providers, list):
        providers = []
    providers = [p for p in providers if not isinstance(p, dict) or p.get("name") != "snowflake-cortex"]
    providers.append({"name": "snowflake-cortex", "base_url": gateway_url,
                      "key_env": "SNOWFLAKE_TOKEN", "api_mode": "chat_completions"})
    data["custom_providers"] = providers
    data["model"] = model_section

    tmp_cfg = hermes_cfg.with_suffix(".yaml.tmp")
    tmp_cfg.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")
    os.chmod(tmp_cfg, 0o600)
    tmp_cfg.replace(hermes_cfg)
except ImportError:
    if not hermes_cfg.exists():
        hermes_cfg.write_text(
            f"custom_providers:\\n  - name: snowflake-cortex\\n    base_url: {gateway_url}\\n    key_env: SNOWFLAKE_TOKEN\\n    api_mode: chat_completions\\nmodel:\n  provider: custom:snowflake-cortex\n  default: {model_slug}\n",
            encoding="utf-8",
        )
        os.chmod(hermes_cfg, 0o600)
PY

chown 1000:1000 "${HERMES_ENV}" "${HERMES_CONFIG}"
chmod 0600 "${CONFIG_ENV}" "${HERMES_ENV}" "${HERMES_CONFIG}"
echo "[render-config] Updated persistent configuration cleanly."
