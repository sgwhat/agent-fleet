# TUI Deploy

Deployment scripts for the dashboard gateway and per-machine zellij discovery service.

## Agent Discovery

```bash
./deploy-agent.sh cpu-nat-094 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'
./deploy-agent.sh cpu-nat-121 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'
```

`../Nginx/scripts/zellij_web_show.cpu-nat-*.sh` is the shared script for all `cpu-nat-*` agent hosts. The `*` is part of the filename, so keep the path quoted when passing it to `deploy-agent.sh`.

## Gateway

```bash
./deploy-gateway.sh cpu-nat-220
```

`deploy-gateway.sh` reads:

- `../Nginx/config/nginx.conf`
- `../Dashboard/index.html`
- `../Dashboard/dashboard-config.example.json` as `dashboard-config.json`

You can override these paths with:

```bash
NGINX_CONF=/path/to/nginx.conf DASHBOARD_INDEX=/path/to/index.html DASHBOARD_CONFIG=/path/to/dashboard-config.json ./deploy-gateway.sh cpu-nat-220
```
