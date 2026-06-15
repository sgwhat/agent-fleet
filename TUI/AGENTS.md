# AGENTS.md — TUI/

Operator-facing deployment assets: the dashboard + Nginx gateway and the
per-machine zellij discovery script. Repo-wide config rules:
[root AGENTS.md](../AGENTS.md) — the relevant `config.env` variables are
`NGINX_IMAGE`, `GATEWAY_SSH_USER`, and `GATEWAY_HOME`.

## Deploy

```bash
cd TUI/deploy
./deploy-agent.sh cpu-nat-094 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'
./deploy-gateway.sh cpu-nat-220
```

- `deploy-agent.sh <host> <script>` installs the zellij discovery script on
  an agent machine.
- `deploy-gateway.sh <host>` deploys the dashboard and Nginx gateway. Pass
  `DASHBOARD_CONFIG=/path/to/dashboard-config.json` for private host
  mappings; `Dashboard/dashboard-config.example.json` is the public
  placeholder.

The deploy scripts read `Dashboard/` and `Nginx/` directly — there are no
duplicate copies to keep in sync.

## Gotcha

`Nginx/scripts/zellij_web_show.cpu-nat-*.sh` is one literal filename — the
`*` is part of the name, not a glob. Always quote the path.

## Development

Run from the repo root:

```bash
python3 -m unittest discover -s TUI/tests
```
