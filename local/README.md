# Local All-in-Docker Variant — Snowflake Cortex

Run Hermes Agent, Hermes Web UI, and n8n locally on Linux, macOS, or Windows through WSL2. Hermes sends model requests to your Snowflake Cortex AI Gateway; the stack itself runs in Docker.

## 1. Prerequisites

- Docker Engine and Docker Compose v2 (Docker Desktop with WSL2 integration on Windows).
- Python 3 and PyYAML on the host used to run `init.sh` (`sudo apt install python3-yaml` on Ubuntu/WSL).
- A Snowflake Cortex AI Gateway endpoint, a bearer token, and a model ID available to that token's role.

## 2. Configure Snowflake

In Snowsight:

```sql
SHOW AI GATEWAYS;
DESCRIBE AI GATEWAY SNOWFLAKE;
```

Copy the exact `base_url` returned by Snowflake. Do not build the URL manually.

Edit `.env` after initialization:

```dotenv
SNOWFLAKE_AI_GATEWAY_URL=https://<account-host>/api/v2/aigateways/SNOWFLAKE
SNOWFLAKE_TOKEN=<your-PAT-or-bearer-token>
SNOWFLAKE_MODEL=<model-id-enabled-in-your-gateway>
```

The gateway URL is the base URL only. The init script appends `/v1` for Hermes' OpenAI Chat Completions-compatible custom provider. The PAT is a secret; keep `local/.env` private and never commit it.

## 3. Start the stack

From a bash shell (WSL on Windows):

```bash
cd local
./init.sh
docker compose up -d
```

Open:

| App | Local URL |
| --- | --- |
| Hermes Web UI | http://localhost:9119 |
| n8n | http://localhost:5678 |
| Hermes API | http://localhost:8642/v1 |

If `init.sh` reports missing Snowflake settings, fill in the three `SNOWFLAKE_*` values and run it again. It writes the custom provider configuration to `local/data/hermes/config.yaml` and the token to a private Hermes environment file.

## 4. n8n ↔ Hermes

1. Open n8n and create the local owner account.
2. Import `../app/n8n-workflows/hermes-agent-starter.json`.
3. In the Ask Hermes Agent node, create a Header Auth credential:
   - Name: `Authorization`
   - Value: `Bearer <HERMES_API_KEY from local/.env>`
4. Test the workflow. n8n calls Hermes at `http://hermes-agent:8642/v1/chat/completions`; Hermes calls Snowflake Cortex.

## 5. Model availability and protocol support

The gateway's model specification controls which models it exposes. An administrator can use a wildcard model entry (`name: '*'`) to expose all models the account is entitled to use, without hardcoding a catalog. Snowflake model-level privileges still apply. Set `SNOWFLAKE_MODEL` to the exact model identifier you want Hermes to use.

This Hermes provider configuration uses Chat Completions. Snowflake's Claude models use the Anthropic Messages API, not Chat Completions; Claude requires a separate Anthropic-compatible provider configuration and is not enabled by this setup.

## 6. Optional Tailscale Sidecar

The existing optional Tailscale sidecar remains available:

```bash
docker compose --profile tailscale up -d
```

Follow the Tailscale environment comments in `.env.example` and the Tailscale Admin Console requirements. No public router ports are needed.

## 7. Updates and backups

```bash
docker compose pull
docker compose up -d
```

Back up `local/data/` regularly. Stop containers before taking a clean SQLite snapshot:

```bash
docker compose down
tar -czf ai-lab-backup.tar.gz data/
docker compose up -d
```
