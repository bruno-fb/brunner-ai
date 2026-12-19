# AI Lab Operator Guide

Welcome to your private cloud AI Lab! Everything runs on your own private network (**Tailscale**) so nobody on the public internet can see or reach it, and all your workflows, chats, memories, and skills are saved safely on a dedicated **75 GB persistent storage disk**.

---

## 1. Getting Connected (One-Time Setup on Your Computer or Phone)

1. Download and install **Tailscale** from [tailscale.com/download](https://tailscale.com/download).
2. Click **Sign in**, choose **Sign in with GitHub**, and sign in with your GitHub account.
3. Make sure the Tailscale toggle in your menu bar / system tray is **Connected**.

Once Tailscale is connected, you can open your AI Lab from any browser on that device.

---

## 2. Opening Your Apps

Replace `<lab-address>` below with the private `.ts.net` address listed for the lab machine in your Tailscale menu (for example, `ai-lab.tail12345.ts.net`):

| App | Private URL | What It Does |
| --- | --- | --- |
| **Hermes Agent Web UI** | `https://<lab-address>` | Chat with Hermes, inspect memories & skills, view analytics and tasks |
| **n8n Automations** | `https://<lab-address>:8443` | Build visual workflows and connect Hermes to schedules, emails, APIs, and tools |

> **Tip:** Bookmark both URLs in your browser! They only work while Tailscale is turned on.

---

## 3. Using Hermes Agent inside n8n

A ready-to-use starter workflow is included in this repository at `app/n8n-workflows/hermes-agent-starter.json`:

1. Open **n8n** (`https://<lab-address>:8443`).
2. Click **Create Workflow → ⋮ (top right) → Import from File** and select `hermes-agent-starter.json`.
3. Double-click the **Ask Hermes Agent** node.
4. Under **Credential for Header Auth**, create a new credential:
   - **Name:** `Authorization`
   - **Value:** `Bearer <HERMES_API_KEY>` *(ask your tech support contact for this key if you don't already have it saved)*
5. Click **Test workflow** — n8n will send a prompt directly to Hermes Agent and display its reply!

Because Hermes exposes an OpenAI-compatible API at `http://hermes-agent:8642/v1` inside the lab, you can reuse that same URL and credential in any n8n HTTP Request or OpenAI-compatible AI node.

---

## 4. Changing the AI Model (Snowflake Cortex)

The model must be exposed by your Snowflake AI Gateway and permitted to the role represented by your token.

1. In GitHub, open **Settings → Secrets and variables → Actions**.
2. Set Secret `SNOWFLAKE_TOKEN` to your Snowflake PAT or supported bearer token.
3. Set Variable `SNOWFLAKE_AI_GATEWAY_URL` to the exact `base_url` returned by `DESCRIBE AI GATEWAY SNOWFLAKE`.
4. Set Variable `SNOWFLAKE_MODEL` to the exact model ID you want to use.
5. Run **Actions → Lab Maintain & Upgrade → sync-config** to update the private VM configuration.

The gateway can expose every model available to your account through a wildcard model entry in its specification. That does not bypass model-level privileges. Hermes currently uses the OpenAI Chat Completions API path; Claude requires the separate Anthropic Messages API path.

## 5. Updating Apps & Backing Up Your Data

Whenever you want to pull the newest versions of Hermes Agent and n8n (while automatically creating a backup first):

1. Open the **Actions** tab in GitHub.
2. Click **Lab Maintain & Upgrade** on the left.
3. Click **Run workflow** and choose:
   - **`upgrade`** — backs up all Hermes + n8n data to `/mnt/data/backups`, updates containers to the newest versions, and checks health.
   - **`backup`** — creates a fresh backup snapshot right now (keeps the 7 most recent backups).
   - **`status`** — checks free disk space on the 75 GB volume and confirms all apps are running.
   - **`reboot`** — cleanly restarts the server if anything ever feels stuck.

---

## 6. Getting Help / Troubleshooting

- **Can't reach the URLs?** Check that **Tailscale** is turned on and signed in on your computer.
- **Hermes reports an authentication or model-access error?** Check that `SNOWFLAKE_TOKEN` is current, that the selected model is exposed by the gateway, and that the token's role has access. Update the GitHub Secret/Variables and run `sync-config`.
- **Something broke after an update?** Every upgrade saves a backup first—just ping your tech support contact and they can roll back in minutes using [docs/MAINTENANCE.md](MAINTENANCE.md).
