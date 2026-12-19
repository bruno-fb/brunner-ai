# Snowflake Cortex AI Gateway setup

This guide configures the OpenAI Chat Completions-compatible path used by Hermes' custom provider. It is an integration guide, not a claim that every Hermes feature or every Cortex model has been validated.

## 1. Discover the gateway endpoint

In Snowsight, run:

```sql
SHOW AI GATEWAYS;
DESCRIBE AI GATEWAY SNOWFLAKE;
```

Use the `base_url` returned by Snowflake. Do not construct the URL manually: private-connectivity accounts can return a different host.

The endpoint normally resembles:

```text
https://<account-host>/api/v2/aigateways/SNOWFLAKE
```

Hermes' custom OpenAI-compatible provider needs the Chat Completions base URL, which is the returned gateway URL plus `/v1`:

```text
https://<account-host>/api/v2/aigateways/SNOWFLAKE/v1
```

Do not use `/api/v2/cortex`: that is the direct Cortex inference endpoint and bypasses AI Gateway controls, traces, and gateway usage attribution.

## 2. Configure gateway model exposure

The gateway only serves models exposed by its specification and allowed to the active Snowflake role. To expose every model that the account is authorized to use, an administrator can use a wildcard model entry:

```yaml
schema_version: 1
models:
  - name: '*'
logging:
  enabled: true
  capture_payload:
    request_response: false
```

Apply gateway specification changes only after reviewing your organization's governance and data-retention requirements. Payload capture is disabled in this example.

## 3. Create credentials

Create a dedicated Snowflake service identity and role with the minimum privileges needed to use the gateway and the intended model set. Generate a Programmatic Access Token (PAT) for initial testing, or use a short-lived OAuth token/key-pair JWT for production.

Set these variables in `local/.env` (never commit this file):

```dotenv
SNOWFLAKE_AI_GATEWAY_URL=https://<account-host>/api/v2/aigateways/SNOWFLAKE
SNOWFLAKE_PAT=<your-token>
SNOWFLAKE_MODEL=<model-id-exposed-by-your-gateway>
```

The token is sent as `Authorization: Bearer <token>`. Treat it as a secret. The URL is not secret, but should be the exact value returned by `SHOW AI GATEWAYS`.

For OCI, add the same values as GitHub Actions Secrets (PAT) and Variables (gateway URL and default model), or preferably retrieve a short-lived token from your approved identity flow. Never put the PAT in a GitHub variable, workflow file, Docker image, or committed configuration.

## 4. Hermes compatibility

Hermes supports custom OpenAI-compatible endpoints using a model configuration similar to:

```yaml
model:
  provider: custom
  default: <model-id-exposed-by-your-gateway>
  base_url: https://<account-host>/api/v2/aigateways/SNOWFLAKE/v1
  key_env: SNOWFLAKE_PAT
```

The model identifier must match the gateway specification and the model access of the Snowflake role. The Hermes custom provider uses `key_env` to read the token from the container environment; do not put a live PAT in `config.yaml`.\n\nModel-specific request parameters can differ. Snowflake documents that GPT-5 models require `max_completion_tokens` rather than `max_tokens`; validate each selected model against the installed Hermes release before treating it as production-ready. This repository has not yet added a model-specific request-rewriting proxy.

The Chat Completions API supports all model families except Claude. Claude models use the Anthropic Messages API at the gateway URL plus `/v1/messages`, and require an Anthropic-compatible client configured to send the Snowflake token as a Bearer token. A Hermes custom OpenAI endpoint alone does not make Claude compatible. Claude support is a separate integration task.

## 5. Smoke test before starting Hermes

Run this from a trusted shell with the environment variables set:

```bash
python - <<'PY'
import os
from openai import OpenAI

gateway = os.environ["SNOWFLAKE_AI_GATEWAY_URL"].rstrip("/")
token = os.environ["SNOWFLAKE_PAT"]
model = os.environ["SNOWFLAKE_MODEL"]

client = OpenAI(api_key=token, base_url=f"{gateway}/v1")
result = client.chat.completions.create(
    model=model,
    messages=[{"role": "user", "content": "Reply with: Cortex gateway connected."}],
)
print(result.choices[0].message.content)
PY
```

Install the OpenAI Python SDK in your test environment first (`python -m pip install openai`). Do not print or log the token.

## 6. Model discovery

The gateway specification controls which model IDs are exposed. An administrator can use `models: [{name: '*'}]` to expose all models the account can access, without maintaining a fixed gateway allowlist. The gateway still enforces the calling role's model privileges.

For a dynamic list filtered to the current Snowflake role, run:

```sql
SHOW CORTEX BASE MODELS IN SCHEMA SNOWFLAKE.MODELS;
```

This command returns each visible model's name, lifecycle status, and regional/cross-region availability; it does not require a warehouse. This repository includes `local/list-models.py`, which runs that command using the Snowflake Python Connector and can write a selected model ID to `local/.env`. The helper does not rely on an undocumented gateway `/v1/models` endpoint.

## 7. Observability and cost

Cortex AI Gateway inference is attributed to the Snowflake identity represented by the token. Gateway traces and usage reporting are available through Snowflake's Cortex AI Gateway observability and cost-management surfaces. The direct Cortex inference endpoint is not a substitute when gateway policy, traces, and gateway attribution are required.

## References

- [Cortex AI Gateway](https://docs.snowflake.com/en/user-guide/snowflake-cortex/cortex-ai-gateway)
- [Inference with Cortex AI Gateway](https://docs.snowflake.com/en/user-guide/snowflake-cortex/cortex-ai-gateway/inference)
- [Hermes custom and self-hosted providers](https://github.com/NousResearch/hermes-agent/blob/main/website/docs/integrations/providers.md)
