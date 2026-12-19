# Maintenance & Tech Support Runbook

This runbook covers day-2 operations, key rotation, safe OS/boot-volume upgrades that preserve the **75 GB persistent volume**, and backup restoration.

---

## 1. How the Two Disks Work

| Disk | Size | Mount | Purpose | Survives OS Rebuild? |
| --- | --- | --- | --- | --- |
| Boot Volume | 50 GB | `/` | Ubuntu 24.04 ARM64, Docker Engine, Tailscale, 2 GB swapfile | Replaced on OS rebuild |
| Persistent Volume (`oci_core_volume.data`) | 75 GB | `/mnt/data` | Hermes memories/skills/sessions/config, n8n DB/workflows/credentials, backups | **Yes (`prevent_destroy = true`)** |

On every boot, `/usr/local/bin/ai-lab-bootstrap.sh` checks `blkid` on `/dev/oracleoci/oraclevdb`. If an `ext4` filesystem already exists, it **never formats the volume**—it simply mounts it at `/mnt/data` and starts Docker Compose against the existing data.

---

## 2. Routine Tasks (No SSH Needed — Via GitHub Actions)

All common operations live under **Actions → Lab Maintain & Upgrade**:

- **Rotate the Snowflake token or change the active model**:
  1. Update Secret `SNOWFLAKE_TOKEN` and/or Variables `SNOWFLAKE_AI_GATEWAY_URL` and `SNOWFLAKE_MODEL` in **Settings → Secrets and variables → Actions**.
  2. Run **Lab Maintain & Upgrade** with `action: sync-config`.
  3. The PAT is delivered to the VM over the private Tailscale SSH session and stored only on the persistent data volume; it is not placed in Terraform state or OCI instance metadata.
- **Upgrade Hermes Agent & n8n containers**:
  1. Run **Lab Maintain & Upgrade** with `action: upgrade` (or `sync-config-and-upgrade` if you also updated `app/docker-compose.yml` or scripts in git).
  2. Automatically creates a timestamped snapshot in `/mnt/data/backups/` before pulling new ARM64 images and restarting containers.
- **Pin or roll back a broken container version**:
  1. Set `HERMES_IMAGE_TAG` or `N8N_IMAGE_TAG` in GitHub Repository Variables to a known-good version tag.
  2. Run **Lab Maintain & Upgrade** with `action: sync-config-and-upgrade`.

---

## 3. Upgrading or Rebuilding the 50 GB Boot Volume (Preserving 75 GB Data)

When you want a fresh Ubuntu boot image (e.g., clean OS upgrade or recovery from a broken host package) without touching the 75 GB persistent volume:

1. Run **Actions → Lab Maintain & Upgrade** with `action: backup` first for extra safety.
2. Run **Actions → Infra Apply → Run workflow** and check **`replace_instance: true`**.
3. OpenTofu executes `tofu apply -replace=oci_core_instance.lab`:
   - Detaches the 75 GB volume cleanly from the old VM.
   - Replaces the 50 GB boot volume + VM with the latest Canonical Ubuntu 24.04 ARM64 image.
   - Re-attaches the exact same 75 GB `oci_core_volume.data` (`prevent_destroy = true`).
   - Boots, detects the existing `ext4` filesystem, mounts `/mnt/data`, rejoins Tailscale via the non-expiring OAuth secret, restores Tailscale Serve HTTPS routes, and starts Hermes + n8n with all prior workflows and memories intact.
4. *(Tip)* After replacing the instance, check **Tailscale Admin Console → Machines** and delete the old offline duplicate node entry if one remains (or rename the new one cleanly).

---

## 4. Direct Tech Support Over Tailscale SSH

Because Tailscale SSH is enabled for `autogroup:admin`, you can SSH straight into the VM from any admin device on the tailnet (no public port 22, no SSH key files):

```bash
ssh ubuntu@<your-ts-hostname>
```

Useful commands on the host:

```bash
# Show private HTTPS URLs
sudo /usr/local/bin/ai-lab-maintain.sh show-urls

# Full status including disk usage, containers, backups, and Tailscale Serve routes
sudo /usr/local/bin/ai-lab-maintain.sh status

# Check bootstrap / boot logs
journalctl -u ai-lab -n 100 --no-pager

# Tail container logs
docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env logs -f --tail=100

# Run Hermes CLI directly against the persistent /mnt/data/hermes state
docker exec -it hermes-agent hermes model
```

---

## 5. Restoring from a Backup on `/mnt/data/backups`

Backups are stored at `/mnt/data/backups/ai-lab-backup-YYYYMMDDTHHMMSSZ.tar.gz` (7 most recent kept automatically):

```bash
ssh ubuntu@<your-ts-hostname>

# 1. Stop containers so SQLite / state files aren't being written
sudo docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env down

# 2. Inspect available backups
sudo ls -lh /mnt/data/backups/

# 3. Restore chosen archive (example)
sudo tar -xzf /mnt/data/backups/ai-lab-backup-YYYYMMDDTHHMMSSZ.tar.gz -C /mnt/data
sudo chown -R 1000:1000 /mnt/data/hermes /mnt/data/n8n

# 4. Start containers back up
sudo docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env up -d
```

---

## 6. Common Troubleshooting

### OCI `Out of host capacity` on Ampere A1 (`VM.Standard.A1.Flex`)
OCI Always Free ARM capacity varies by Availability Domain:
1. Change `AVAILABILITY_DOMAIN_INDEX` in GitHub Repository Variables from `0` to `1` (or `2`).
2. Re-run **Actions → Infra Apply**.
*(Note: Once the 75 GB persistent volume is created in an Availability Domain, keep `AVAILABILITY_DOMAIN_INDEX` matched to that AD so the volume and VM stay in the same AD.)*

### Tailscale Serve returns an HTTPS certificate error
Confirm **MagicDNS** and **HTTPS Certificates** are both enabled in **Tailscale Admin Console → DNS**, then run **Actions → Lab Maintain & Upgrade** with `action: repair-serve`.

### Hermes Dashboard rejects Host header or asks for session token
- Run `sudo /usr/local/bin/ai-lab-maintain.sh sync-config` (or the `sync-config` workflow) so `HERMES_DASHBOARD_PUBLIC_URL` matches the current Tailscale MagicDNS FQDN.
- To view the persisted session token over Tailscale SSH: `sudo grep HERMES_DASHBOARD_SESSION_TOKEN /mnt/data/config/.env`.

### Tearing Down Compute While Keeping Data
Running **Actions → Infra Destroy** requires typing `DESTROY-COMPUTE` and destroys only the VM and networking. `oci_core_volume.data` has `prevent_destroy = true` in HCL so your 75 GB persistent disk is never deleted accidentally. To permanently remove the 75 GB volume too, remove `prevent_destroy = true` in `infra/storage.tf` intentionally and delete it via OCI Console or OpenTofu.
