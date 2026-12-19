#!/usr/bin/env bash
set -euo pipefail

# Idempotent boot script invoked by ai-lab.service on every boot.
# 1. Waits for the 75 GB OCI paravirtualized block volume and mounts it at /mnt/data
#    (formatting ONLY if unformatted, so OS rebuilds never wipe persistent data).
# 2. Joins Tailscale (supports OAuth client secrets tskey-client-* and auth keys tskey-auth-*)
#    and scrubs the bootstrap auth key from disk once joined.
# 3. Discovers the Tailscale MagicDNS FQDN dynamically, renders persistent configs,
#    configures Tailscale Serve HTTPS routes, and launches Docker Compose.

DEVICE_LINK="/dev/oracleoci/oraclevdb"
MOUNT_POINT="/mnt/data"
BOOTSTRAP_ENV="/etc/ai-lab/bootstrap.env"

log() {
  echo "[ai-lab-bootstrap] $*"
}

# 1. Wait for OCI paravirtualized block volume attachment (can arrive after VM boot).
log "Waiting for persistent block device ${DEVICE_LINK}..."
for _ in $(seq 1 60); do
  if [[ -b "${DEVICE_LINK}" ]]; then
    break
  fi
  sleep 5
done

if [[ ! -b "${DEVICE_LINK}" ]]; then
  log "ERROR: Block device ${DEVICE_LINK} did not appear within 300s."
  exit 1
fi

REAL_DEV="$(readlink -f "${DEVICE_LINK}")"
log "Found persistent block device: ${REAL_DEV}"

# 2. Format ONLY if there is no existing filesystem on the persistent volume.
EXISTING_FS="$(blkid -o value -s TYPE "${REAL_DEV}" || true)"
if [[ -z "${EXISTING_FS}" ]]; then
  log "No existing filesystem detected on ${REAL_DEV}; formatting as ext4 (ai-lab-data)..."
  mkfs.ext4 -F -L ai-lab-data "${REAL_DEV}"
else
  log "Detected existing ${EXISTING_FS} filesystem on ${REAL_DEV}; preserving data."
fi

mkdir -p "${MOUNT_POINT}"
DEV_UUID="$(blkid -o value -s UUID "${REAL_DEV}")"

if ! grep -q "${DEV_UUID}" /etc/fstab; then
  echo "UUID=${DEV_UUID} ${MOUNT_POINT} ext4 defaults,nofail,discard 0 2" >> /etc/fstab
  log "Added UUID=${DEV_UUID} mount entry to /etc/fstab."
fi

if ! mountpoint -q "${MOUNT_POINT}"; then
  mount "${MOUNT_POINT}"
  log "Mounted ${MOUNT_POINT}."
fi

# 3. Ensure persistent directory tree & UID 1000 ownership (matches ubuntu, n8n, hermes).
mkdir -p \
  "${MOUNT_POINT}/config" \
  "${MOUNT_POINT}/hermes" \
  "${MOUNT_POINT}/n8n" \
  "${MOUNT_POINT}/n8n-templates" \
  "${MOUNT_POINT}/backups"

chown -R 1000:1000 \
  "${MOUNT_POINT}/hermes" \
  "${MOUNT_POINT}/n8n" \
  "${MOUNT_POINT}/n8n-templates"

# Copy latest compose & starter workflow from image into persistent volume.
cp /opt/ai-lab/docker-compose.yml "${MOUNT_POINT}/config/docker-compose.yml"
if [[ -f /opt/ai-lab/templates/hermes-agent-starter.json ]]; then
  cp /opt/ai-lab/templates/hermes-agent-starter.json "${MOUNT_POINT}/n8n-templates/hermes-agent-starter.json"
  chown 1000:1000 "${MOUNT_POINT}/n8n-templates/hermes-agent-starter.json"
fi

# 4. Load bootstrap env if present (first boot or freshly replaced boot disk).
if [[ -f "${BOOTSTRAP_ENV}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${BOOTSTRAP_ENV}"
  set +a
fi

# 5. Join Tailscale if not already running/authenticated.
TS_STATE="$(tailscale status --json 2>/dev/null | jq -r '.BackendState // "NoState"' || echo "NoState")"
if [[ "${TS_STATE}" != "Running" ]]; then
  if [[ -z "${TS_AUTH_KEY:-}" ]]; then
    log "ERROR: Tailscale is not running and TS_AUTH_KEY is empty."
    exit 1
  fi

  TS_UP_ARGS=(
    "--ssh"
    "--hostname=${TS_HOSTNAME:-ai-lab}"
  )

  if [[ "${TS_AUTH_KEY}" == tskey-client-* ]]; then
    # Tailscale OAuth client secret: non-expiring, requires tag advertisement.
    TS_UP_ARGS+=(
      "--auth-key=${TS_AUTH_KEY}?ephemeral=false&preauthorized=true"
      "--advertise-tags=${TS_TAGS:-tag:ai-lab}"
    )
  else
    TS_UP_ARGS+=("--auth-key=${TS_AUTH_KEY}")
    if [[ -n "${TS_TAGS:-}" ]]; then
      TS_UP_ARGS+=("--advertise-tags=${TS_TAGS}")
    fi
  fi

  log "Bringing up Tailscale with Tailscale SSH enabled..."
  tailscale up "${TS_UP_ARGS[@]}"
fi

# Scrub one-time bootstrap secrets file after Tailscale joins so OAuth secret
# does not remain on the boot disk long-term.
TS_FQDN=""
for _ in $(seq 1 30); do
  TS_FQDN="$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // ""' | sed 's/\.$//' || true)"
  if [[ -n "${TS_FQDN}" ]]; then
    break
  fi
  sleep 2
done

if [[ -z "${TS_FQDN}" ]]; then
  log "ERROR: Could not determine Tailscale MagicDNS FQDN. Ensure MagicDNS & HTTPS are enabled in Tailscale Admin."
  exit 1
fi

# 6. Render persistent config on /mnt/data (preserving existing data if boot disk was rebuilt).
if [[ -f "${BOOTSTRAP_ENV}" ]]; then
  NEW_TS_FQDN="${TS_FQDN}" \
  NEW_TZ="${TZ:-UTC}" \
  NEW_SNOWFLAKE_TOKEN="${SNOWFLAKE_TOKEN:-}" \
  NEW_SNOWFLAKE_AI_GATEWAY_URL="${SNOWFLAKE_AI_GATEWAY_URL:-}" \
  NEW_SNOWFLAKE_MODEL="${SNOWFLAKE_MODEL:-}" \
  NEW_N8N_ENCRYPTION_KEY="${N8N_ENCRYPTION_KEY:-}" \
  NEW_HERMES_API_KEY="${HERMES_API_KEY:-}" \
  NEW_HERMES_DASHBOARD_SESSION_TOKEN="${HERMES_DASHBOARD_SESSION_TOKEN:-}" \
  NEW_HERMES_IMAGE_TAG="${HERMES_IMAGE_TAG:-latest}" \
  NEW_N8N_IMAGE_TAG="${N8N_IMAGE_TAG:-latest}" \
  /usr/local/bin/render-config.sh

  rm -f "${BOOTSTRAP_ENV}"
  log "Removed temporary bootstrap credentials file."
else
  # Reboot path: just ensure TS_FQDN stays synced without overwriting secrets.
  NEW_TS_FQDN="${TS_FQDN}" /usr/local/bin/render-config.sh
fi

# 7. Configure Tailscale Serve HTTPS routes (private to tailnet only; zero Funnel).
log "Configuring Tailscale Serve private HTTPS routes..."
tailscale serve --bg --https=443 http://127.0.0.1:9119
tailscale serve --bg --https=8443 http://127.0.0.1:5678
tailscale serve --bg --https=8642 http://127.0.0.1:8642

# 8. Start/update Docker Compose stack.
log "Starting AI Lab containers..."
docker compose \
  -f "${MOUNT_POINT}/config/docker-compose.yml" \
  --env-file "${MOUNT_POINT}/config/.env" \
  up -d --remove-orphans

log "AI Lab bootstrap complete."
