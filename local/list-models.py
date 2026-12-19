#!/usr/bin/env python3
"""List Cortex Base Models visible to the configured Snowflake role.

Reads local/.env without executing it. With --select, writes the chosen model ID
back to SNOWFLAKE_MODEL in local/.env; run ./init.sh afterwards to apply it.
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path

ENV_FILE = Path(__file__).with_name(".env")


def read_env_file() -> None:
    if not ENV_FILE.exists():
        return
    for raw in ENV_FILE.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
            value = value[1:-1]
        os.environ.setdefault(key.strip(), value)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--select", action="store_true", help="interactively choose a model and update local/.env")
    args = parser.parse_args()
    read_env_file()

    required = ("SNOWFLAKE_ACCOUNT", "SNOWFLAKE_USER", "SNOWFLAKE_TOKEN")
    missing = [key for key in required if not os.environ.get(key)]
    if missing:
        parser.error("missing " + ", ".join(missing) + " in local/.env")

    try:
        import snowflake.connector
    except ImportError:
        parser.error("install dependencies first: python -m pip install -r local/requirements.txt")

    params = {
        "account": os.environ["SNOWFLAKE_ACCOUNT"],
        "user": os.environ["SNOWFLAKE_USER"],
        "authenticator": "PROGRAMMATIC_ACCESS_TOKEN",
        "token": os.environ["SNOWFLAKE_TOKEN"],
    }
    if os.environ.get("SNOWFLAKE_ROLE"):
        params["role"] = os.environ["SNOWFLAKE_ROLE"]

    with snowflake.connector.connect(**params) as conn:
        cur = conn.cursor()
        try:
            cur.execute("SHOW CORTEX BASE MODELS IN SCHEMA SNOWFLAKE.MODELS")
            columns = [d[0].lower() for d in cur.description]
            rows = [dict(zip(columns, row)) for row in cur.fetchall()]
        finally:
            cur.close()

    models = sorted(rows, key=lambda row: str(row.get("name", "")).lower())
    if not models:
        print("No Cortex Base Models are visible to this Snowflake role.")
        return 0

    for index, model in enumerate(models, 1):
        name = model.get("name", "")
        status = model.get("lifecycle_status") or "status unknown"
        note = " — Claude Messages adapter not configured" if str(name).lower().startswith("claude-") else ""
        print(f"{index:>3}. {name}  [{status}]{note}")

    if not args.select:
        print(f"\n{len(models)} models visible. Run with --select to choose one.")
        return 0

    while True:
        choice = input("\nModel number (q to cancel): ").strip()
        if choice.lower() == "q":
            return 0
        if choice.isdigit() and 1 <= int(choice) <= len(models):
            selected = str(models[int(choice) - 1].get("name", ""))
            if selected.lower().startswith("claude-"):
                print("Claude requires the separate Anthropic Messages integration, which is not enabled in this Hermes setup.")
                continue
            lines = ENV_FILE.read_text(encoding="utf-8").splitlines()
            replaced = False
            output = []
            for line in lines:
                if line.startswith("SNOWFLAKE_MODEL="):
                    output.append(f"SNOWFLAKE_MODEL={selected}")
                    replaced = True
                else:
                    output.append(line)
            if not replaced:
                output.append(f"SNOWFLAKE_MODEL={selected}")
            ENV_FILE.write_text("\n".join(output) + "\n", encoding="utf-8")
            try:
                ENV_FILE.chmod(0o600)
            except OSError:
                pass
            print(f"Selected {selected}. Run ./init.sh, then docker compose up -d.")
            return 0
        print("Enter a valid number or q.")


if __name__ == "__main__":
    raise SystemExit(main())
