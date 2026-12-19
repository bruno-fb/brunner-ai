# Initial Setup Guide (Builder)

Everything runs inside **GitHub Actions**—you do not need OpenTofu installed locally. Because this is a **public repository**, **never commit** OCIDs, regions, namespaces, tailnet names, IPs, or API keys; enter them exclusively as GitHub Secrets and Variables below.

---

## 1. Prerequisites Overview

You will configure four free/pay-as-you-go services:
1. **Oracle Cloud Infrastructure (OCI)** — API key + S3-compatible state bucket (Always Free)
2. **Tailscale** — Tailnet backed by your **GitHub Organization** + OAuth client
3. **Snowflake Cortex AI Gateway** — gateway URL, authorized model ID, and PAT/OAuth bearer token
4. **GitHub Repository / Environment** — Secrets, Variables, and collaborator permissions

---

## 2. OCI Setup (Always Free)

### 2.1 Collect OCI API Credentials
1. In the OCI Console, open your **Profile → User Settings → API Keys → Add API Key**.
2. Generate a new key pair, download the private key (`.pem`), and copy the **Configuration File Preview** values:
   - `tenancy` → `OCI_TENANCY_OCID`
   - `user` → `OCI_USER_OCID`
   - `fingerprint` → `OCI_FINGERPRINT`
   - `region` → `OCI_REGION`
   - Contents of the downloaded `.pem` file → `OCI_PRIVATE_KEY`
3. Decide which compartment to deploy into (the root compartment OCID equals `OCI_TENANCY_OCID`, or create a dedicated compartment) → `OCI_COMPARTMENT_OCID`.

### 2.2 Create OCI Object Storage Bucket for OpenTofu State (Free Tier)
OCI Always Free includes 20 GB of Object Storage.
1. Go to **Storage → Buckets → Create Bucket**:
   - Name: pick a private name (e.g. `tofu-state-ai-lab`) → `OCI_STATE_BUCKET`
   - Visibility: **Private**
   - Enable **Object Versioning** (recommended for state recovery)
2. Find your Object Storage **Namespace** under **Governance & Administration → Tenancy Details** → `OCI_NAMESPACE`.
3. Create S3-compatible credentials under **Profile → User Settings → Customer Secret Keys → Generate Secret Key**:
   - Access Key → `OCI_S3_ACCESS_KEY`
   - Secret Key (shown once) → `OCI_S3_SECRET_KEY`

---

## 3. Tailscale Setup (GitHub Organization)

1. Go to [login.tailscale.com](https://login.tailscale.com) and sign in using **GitHub** (select your GitHub Organization so all org members—such as you and the lab operator—share the same tailnet).
2. In the **Tailscale Admin Console → DNS**:
   - Enable **MagicDNS**
   - Enable **HTTPS Certificates** (required for `tailscale serve` automatic TLS)
3. In **Access Controls**, configure `tagOwners` and `ssh` so the VM (`tag:ai-lab`), GitHub Actions (`tag:ci`), and your tailnet members can access the lab:

```jsonc
{
  "tagOwners": {
    "tag:ai-lab": ["autogroup:admin"],
    "tag:ci": ["autogroup:admin"]
  },
  "grants": [
    {
      "src": ["autogroup:member"],
      "dst": ["tag:ai-lab"],
      "ip": ["*"]
    },
    {
      "src": ["tag:ci"],
      "dst": ["tag:ai-lab"],
      "ip": ["tcp:22"]
    }
  ],
  "ssh": [
    {
      "action": "accept",
      "src": ["autogroup:admin", "tag:ci"],
      "dst": ["tag:ai-lab"],
      "users": ["ubuntu", "root"]
    }
  ]
}
```

4. In **Settings → OAuth clients → Generate OAuth client**:
   - Scopes: **Auth Keys → Write**
   - Tags: select both `tag:ai-lab` and `tag:ci`
   - Save the **Client ID** → `TS_OAUTH_CLIENT_ID`
   - Save the **Client Secret** (`tskey-client-...`) → `TS_OAUTH_SECRET`
   - *Why OAuth?* Unlike standard auth keys, OAuth client secrets do not expire after 90 days—both initial VM enrollment and GitHub Actions maintenance SSH use this single credential.

---

## 4. Snowflake Cortex AI Gateway Setup

1. In Snowsight, run:

   ```sql
   SHOW AI GATEWAYS;
   DESCRIBE AI GATEWAY SNOWFLAKE;
   ```

2. Copy the exact `base_url` returned by `DESCRIBE`. Do not construct it manually; private-connectivity accounts can use a different hostname.
3. Ensure your Snowflake role has `USAGE` on the gateway and the required model privileges.
4. To expose all models your account is authorized to use without maintaining a fixed list, an administrator can configure the gateway specification with:

   ```yaml
   schema_version: 1
   models:
     - name: '*'
   logging:
     enabled: true
     capture_payload:
       request_response: false
   ```

   This does not bypass model-level access controls. The role still needs access to each model. Review data governance before enabling payload capture; it is disabled here.

5. Create a dedicated Snowflake service identity and generate a Programmatic Access Token (PAT) for initial setup. For production, prefer short-lived OAuth or key-pair JWT credentials where available. Send credentials as `Authorization: Bearer <token>`.
6. Store the PAT as GitHub Actions Secret `SNOWFLAKE_TOKEN`. Store the exact gateway `base_url` as Variable `SNOWFLAKE_AI_GATEWAY_URL` and a model identifier exposed by the gateway as Variable `SNOWFLAKE_MODEL`.

The Chat Completions endpoint supports all gateway model families except Claude. Claude uses the Anthropic Messages API and needs a separate Anthropic-compatible client path. This repository's Hermes integration currently configures Chat Completions; it does not claim Claude support.

See [Snowflake Cortex AI Gateway setup](SNOWFLAKE-CORTEX-GATEWAY.md) for the smoke test and details.

## 5. Generate Random App & Encryption Secrets

Run these locally (never commit the outputs) or use a password manager to generate 32-byte hex secrets:

```bash
openssl rand -hex 32   # -> TOFU_STATE_ENCRYPTION_PASSPHRASE (save in your password manager!)
openssl rand -hex 32   # -> N8N_ENCRYPTION_KEY (save in your password manager!)
openssl rand -hex 32   # -> HERMES_API_KEY (share with operator to connect n8n -> Hermes)
openssl rand -base64 32 # -> HERMES_DASHBOARD_SESSION_TOKEN (optional; auto-generated if blank)
```

> **Important:** Back up `TOFU_STATE_ENCRYPTION_PASSPHRASE` and `N8N_ENCRYPTION_KEY` in a password manager. Losing the OpenTofu passphrase locks the encrypted state file; losing the n8n encryption key prevents n8n from decrypting saved workflow credentials.

---

## 6. Configure GitHub Environment, Secrets & Variables

1. In your GitHub repo, go to **Settings → Environments → New environment** and name it `production`.
   - *(Optional)* Enable **Required reviewers** and add yourself (and/or the operator) so `Infra Apply` and `Infra Destroy` pause for a 1-click approval.
2. Under **Settings → Collaborators and teams**, grant the operator **Admin** (or **Maintain** + Environment secret access) if you want them to be able to update/trigger workflows and manage shared project secrets. Note that GitHub Secrets are write-only once saved, so share `HERMES_API_KEY` (for wiring n8n) and `HERMES_DASHBOARD_SESSION_TOKEN` (if pinned) via a password manager or secure note.

### Required GitHub Secrets (`Settings → Secrets and variables → Actions → Secrets`)

Store all of the following as **Secrets** (not Variables) so GitHub automatically masks them in public workflow logs:

| Secret Name | Required | Description |
| --- | --- | --- |
| `OCI_TENANCY_OCID` | Yes | OCI Tenancy OCID |
| `OCI_USER_OCID` | Yes | OCI API User OCID |
| `OCI_COMPARTMENT_OCID` | Yes | Target OCI Compartment OCID |
| `OCI_FINGERPRINT` | Yes | OCI API Key Fingerprint |
| `OCI_PRIVATE_KEY` | Yes | Full PEM contents of OCI API private key |
| `OCI_REGION` | Yes | OCI region (e.g., `us-ashburn-1`) |
| `OCI_NAMESPACE` | Yes | OCI Object Storage tenancy namespace |
| `OCI_STATE_BUCKET` | Yes | OCI Object Storage bucket name for OpenTofu state |
| `OCI_S3_ACCESS_KEY` | Yes | OCI Customer Secret Key Access Key |
| `OCI_S3_SECRET_KEY` | Yes | OCI Customer Secret Key Secret Key |
| `TOFU_STATE_ENCRYPTION_PASSPHRASE` | Yes | 16+ char passphrase for OpenTofu state encryption |
| `TS_OAUTH_CLIENT_ID` | Yes | Tailscale OAuth Client ID |
| `TS_OAUTH_SECRET` | Yes | Tailscale OAuth Client Secret (`tskey-client-...`) |
| `TS_HOSTNAME` | Yes | Tailscale node name (e.g., `ai-lab`) |
| `N8N_ENCRYPTION_KEY` | Yes | 32-char secret for n8n credential encryption |
| `HERMES_API_KEY` | Yes | 32-char Bearer token for Hermes OpenAI-compatible API |
| `SNOWFLAKE_TOKEN` | Yes | Snowflake PAT or other supported bearer token for Cortex AI Gateway |
| `HERMES_DASHBOARD_SESSION_TOKEN` | Optional | Pinned Hermes Web UI session token (auto-generated on `/mnt/data` if blank) |
| `SSH_PUBLIC_KEY` | Optional | Break-glass SSH public key (Tailscale SSH works without this) |

### GitHub Variables (`Settings → Secrets and variables → Actions → Variables`)

Non-identifying knobs that the operator can adjust anytime:

| Variable Name | Default | Description |
| --- | --- | --- |
| `SNOWFLAKE_AI_GATEWAY_URL` | — | Exact gateway base URL returned by `DESCRIBE AI GATEWAY SNOWFLAKE` |
| `SNOWFLAKE_MODEL` | — | Model ID exposed by the gateway and permitted to the token role |
| `LAB_TIMEZONE` | `UTC` | IANA timezone for n8n schedules (e.g., `America/Chicago`) |
| `AVAILABILITY_DOMAIN_INDEX` | `0` | OCI Availability Domain index (`0`, `1`, or `2` if an AD is out of A1 capacity) |
| `HERMES_IMAGE_TAG` | `latest` | Docker image tag for `nousresearch/hermes-agent` |
| `N8N_IMAGE_TAG` | `latest` | Docker image tag for `docker.n8n.io/n8nio/n8n` |
| `PROJECT_NAME` | `ai-lab` | Generic OCI resource name prefix |

---

## 7. Deploy the Lab

1. Open **Actions → Infra Plan & Validate → Run workflow** to confirm everything validates and plans cleanly.
2. Open **Actions → Infra Apply → Run workflow** (leave `replace_instance` unchecked).
   - *If OCI reports `Out of host capacity`*: change `AVAILABILITY_DOMAIN_INDEX` to `1` (or `2`) in GitHub Variables and re-run `Infra Apply`.
3. Wait **3–5 minutes** after `Infra Apply` succeeds for cloud-init to finish installing Docker, mounting `/mnt/data`, joining Tailscale, and pulling the ARM64 containers.
4. Verify in **Tailscale Admin Console → Machines** that your new node appears as connected (tagged `tag:ai-lab`).
5. Run **Actions → Lab Maintain & Upgrade → Run workflow** with `action: sync-config` to deliver the Snowflake token over private Tailscale SSH and activate the Hermes provider. The PAT is not stored in Terraform state or OCI instance metadata.
6. Run **Actions → Lab Maintain & Upgrade → Run workflow** with `action: status` to confirm `/mnt/data` (75 GB), all three containers (`hermes-agent`, `hermes-dashboard`, `n8n`), and all three Tailscale Serve HTTPS routes are healthy.

---

## 8. First-Time App Wiring (Hermes ↔ n8n)

1. From any device connected to your Tailscale tailnet, open:
   - **Hermes Web UI:** `https://<your-ts-hostname>.<your-tailnet>.ts.net`
   - **n8n:** `https://<your-ts-hostname>.<your-tailnet>.ts.net:8443`
2. Complete n8n's initial owner account creation screen (stored persistently on `/mnt/data/n8n`).
3. In n8n, import the pre-built starter workflow from `app/n8n-workflows/hermes-agent-starter.json`:
   - Click **Workflows → Add workflow → ⋮ → Import from File** (or copy/paste the JSON).
   - Open the **Ask Hermes Agent** node → create a **Header Auth** credential:
     - **Name:** `Authorization`
     - **Value:** `Bearer <your HERMES_API_KEY>`
   - Click **Test workflow** to confirm n8n talks to Hermes over the private Docker bridge (`http://hermes-agent:8642/v1/chat/completions`) and Hermes responds via Snowflake Cortex AI Gateway.
4. n8n can call Hermes through the private Docker bridge. Hermes is responsible for sending inference to Snowflake Cortex.
