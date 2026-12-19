# Private AI Lab — Snowflake Cortex AI Gateway

A personal learning and experimentation project for building a private, self-hosted AI environment with **Hermes Agent**, **Snowflake Cortex AI Gateway**, **n8n**, and **Oracle Cloud Infrastructure**.

> **Learning project:** I'm making these changes to learn how to design, deploy, secure, and operate AI infrastructure; integrate agent frameworks with governed model APIs; and understand cloud automation, observability, and multi-model orchestration. This is an independent community project, not an official Snowflake, Nous Research, or Oracle implementation.

This repository started as a fork of [brunner-labs/brunner-ai](https://github.com/brunner-labs/brunner-ai). The original project's infrastructure approach—OCI, OpenTofu, Tailscale, Docker Compose, and GitHub Actions—is retained as the foundation. The intended model-routing migration is from OpenRouter to Snowflake Cortex AI Gateway.

## Project status

**Migration in progress.** The infrastructure foundation is inherited from the upstream project. Snowflake gateway integration is being developed and validated incrementally; do not assume every deployment path is already configured for Cortex until the relevant setup and runtime changes are complete.

## Goals

- Use Snowflake Cortex AI Gateway as the governed model-inference entry point.
- Use the models enabled for my Snowflake account and exposed by the gateway specification.
- Run Hermes Agent and its Web UI, with n8n for workflow automation.
- Support both local development (Windows via WSL2, Linux, and macOS) and an OCI ARM64 deployment.
- Keep services private behind Tailscale; avoid exposing application ports publicly.
- Keep credentials out of source control and use least-privilege Snowflake access.
- Learn and document model integration, deployment automation, operations, security, and observability.

## Target architecture

```mermaid
flowchart LR
  Devices["Windows / Linux / macOS / iPhone"] --> Tail["Private Tailscale network"]
  Tail --> UI["Hermes Web UI"]
  Tail --> N8N["n8n"]
  N8N --> Hermes["Hermes Agent Gateway"]
  UI --> Hermes
  Hermes -->|"OpenAI Chat Completions"| Gateway["Snowflake Cortex AI Gateway"]
  Hermes -.->|"Anthropic Messages for Claude; integration to validate"| Gateway
  Gateway --> Models["Account-authorized, gateway-exposed models"]
  GHA["GitHub Actions"] --> Tofu["OpenTofu"]
  Tofu --> OCI["Oracle Cloud Infrastructure"]
  OCI --> Hermes
```

## Snowflake Cortex AI Gateway

The gateway endpoint must be discovered from the Snowflake account rather than assembled manually:

```sql
SHOW AI GATEWAYS;
DESCRIBE AI GATEWAY SNOWFLAKE;
```

Use the returned `base_url`. The gateway API paths are:

| API | Path | Model families |
| --- | --- | --- |
| OpenAI Chat Completions | `/v1/chat/completions` | OpenAI, Grok, Llama, Mistral, DeepSeek, Snowflake and other supported non-Claude models |
| Anthropic Messages | `/v1/messages` | Claude models |
| OpenAI Responses | `/v1/responses` | OpenAI models only; preview limitations may apply |

Authentication uses a Snowflake OAuth token, key-pair JWT, or Programmatic Access Token (PAT) as a bearer token. Prefer short-lived credentials for production where practical. The token's active Snowflake role must have gateway `USAGE` and the required model access. A model must also be exposed by the gateway specification.

To expose all models the account is authorized to use, the gateway specification can use a wildcard model entry (`name: '*'`). This is an administrator-controlled gateway setting, not a way to bypass account-level model permissions.

**Important compatibility note:** Hermes' custom OpenAI-compatible endpoint can be used for Chat Completions. Claude uses the Anthropic Messages protocol, so Claude support requires a separately configured Anthropic-compatible Hermes provider or a verified adapter. This project will not claim Claude works through the Chat Completions endpoint.

## Deployment options

| Environment | Intended setup |
| --- | --- |
| Local | Docker Compose on Linux/macOS or Windows with WSL2 |
| Cloud | OCI Ampere ARM64 VM, provisioned with OpenTofu |
| Private access | Tailscale; no public application ports |
| Automation | GitHub Actions |
| Agent/workflows | Hermes Agent and n8n |

The inherited OCI sizing and free-tier eligibility depend on current Oracle account limits and regional capacity. Review the infrastructure plan before applying it.

## Documentation

- [Snowflake Cortex AI Gateway setup](docs/SNOWFLAKE-CORTEX-GATEWAY.md) — Discover the gateway endpoint, configure model exposure and credentials, and smoke-test inference.\n- [OCI setup guide](docs/SETUP.md)
- [Local Docker guide](local/README.md)
- [Operator guide](docs/OPERATOR-GUIDE.md)
- [Maintenance runbook](docs/MAINTENANCE.md)

These documents are being migrated from the upstream OpenRouter-based setup. Until the migration is complete, treat any remaining provider-specific instructions in the linked guides as legacy and do not configure OpenRouter for this project.

## Repository layout

| Path | Purpose |
| --- | --- |
| `infra/` | OpenTofu definitions for OCI networking, compute, storage, and cloud-init |
| `app/docker-compose.yml` | Cloud Docker Compose services |
| `app/scripts/` | Bootstrap, configuration rendering, and maintenance scripts |
| `app/n8n-workflows/` | Starter n8n workflow |
| `local/` | Local Docker Compose deployment |
| `.github/workflows/` | Infrastructure and maintenance workflows |

## Security notes

- Never commit Snowflake PATs, OAuth tokens, private keys, OCI credentials, Tailscale keys, or application secrets.
- Store deployment credentials in GitHub Actions Secrets or a dedicated secret manager.
- Use a dedicated Snowflake service identity and least-privilege role for the gateway.
- Avoid enabling request/response payload capture unless the data-handling implications are understood.
- Keep TLS verification enabled and keep Hermes, n8n, and their data volumes private.

## Attribution

This project is derived from [brunner-labs/brunner-ai](https://github.com/brunner-labs/brunner-ai). The upstream repository's license and notices are retained. This fork is independently modified for personal learning and experimentation. Snowflake, Oracle, Tailscale, Nous Research, and n8n are trademarks of their respective owners; this project is not affiliated with or endorsed by them.

## License

See [LICENSE](LICENSE) for the applicable license and upstream terms.
