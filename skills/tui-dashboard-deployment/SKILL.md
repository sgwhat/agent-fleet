---
name: tui-dashboard-deployment
description: Use when deploying or debugging this repository's TUI dashboard, Nginx gateway, or per-host zellij discovery scripts.
---

# TUI Dashboard Deployment

## Overview

Use this skill for `TUI/`, the operator-facing dashboard, Nginx gateway, and
per-machine zellij discovery deployment. The main paths are
`TUI/deploy/deploy-agent.sh`, `TUI/deploy/deploy-gateway.sh`,
`TUI/Dashboard/`, and `TUI/Nginx/`.

## Workflow

1. Read `TUI/AGENTS.md` and `TUI/deploy/README.md`.
2. Decide whether the task targets an agent host or the gateway host.
3. Deploy the discovery script to each agent host with
   `TUI/deploy/deploy-agent.sh`.
4. Deploy the dashboard and Nginx gateway with
   `TUI/deploy/deploy-gateway.sh`.
5. Use private dashboard host mappings through `DASHBOARD_CONFIG`; keep
   `TUI/Dashboard/dashboard-config.example.json` public-safe.
6. Run `python3 -m unittest discover -s TUI/tests` after changing dashboard
   config parsing, deployment inputs, or generated Nginx/dashboard behavior.

## Commands

From `TUI/deploy/`:

```bash
./deploy-agent.sh cpu-nat-094 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'
./deploy-gateway.sh cpu-nat-220
```

The `*` in `TUI/Nginx/scripts/zellij_web_show.cpu-nat-*.sh` is a literal
filename character, not a glob. Always quote the path.

Override gateway inputs only when using private or environment-specific files:

```bash
NGINX_CONF=/path/to/nginx.conf \
DASHBOARD_INDEX=/path/to/index.html \
DASHBOARD_CONFIG=/path/to/dashboard-config.json \
./deploy-gateway.sh cpu-nat-220
```

## Rules

- Do not duplicate dashboard or Nginx assets into deploy-specific copies. The
  deploy scripts read `TUI/Dashboard` and `TUI/Nginx` directly.
- Keep real host mappings, private URLs, and credentials out of committed
  example config files.
- Do not expand the literal `zellij_web_show.cpu-nat-*.sh` filename in shell
  commands.
- TUI deploy scripts do not read root `config.env` or `config.local.env`.
  Pass deploy overrides such as `NGINX_IMAGE`, `GATEWAY_SSH_USER`, and
  `GATEWAY_HOME` in the caller environment.

## Debugging

- If agent discovery is missing, verify the deployed discovery script path and
  zellij availability on the agent host.
- If the gateway serves stale host data, verify which `DASHBOARD_CONFIG` was
  passed to `deploy-gateway.sh`.
- If deploy commands fail over SSH, inspect `GATEWAY_SSH_USER`,
  `GATEWAY_HOME`, and host reachability before changing scripts.
- If dashboard config parsing changes, add or update tests under `TUI/tests`.

## Output Contract

When reporting TUI deployment work, include:

- agent host or gateway host targeted
- exact deploy command and overridden input paths
- dashboard config source used
- whether the literal discovery script path was quoted
- validation command and result

## Validation

```bash
python3 -m unittest discover -s TUI/tests
```
