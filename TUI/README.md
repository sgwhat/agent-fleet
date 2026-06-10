# TUI

Dashboard and gateway deployment assets.

```text
TUI/
├── deploy/
│   ├── deploy-agent.sh
│   └── deploy-gateway.sh
├── Dashboard/
│   ├── dashboard-config.example.json
│   └── index.html
└── Nginx/
    ├── config/nginx.conf
    └── scripts/zellij_web_show.cpu-nat-*.sh
```

There are no duplicate `deploy/gateway` or `deploy/agents` copies. The deploy scripts read from `Dashboard/` and `Nginx/` directly.

`Dashboard/dashboard-config.example.json` is the public placeholder status-source config. Deploy private host mappings by passing `DASHBOARD_CONFIG=/path/to/dashboard-config.json` to `deploy/deploy-gateway.sh`.

`Nginx/scripts/zellij_web_show.cpu-nat-*.sh` is the single agent-side zellij discovery script used for all `cpu-nat-*` machines. The `*` is part of the filename, so quote the path if your shell or tooling treats it as a glob.

```bash
cd /path/to/sii-agent-fleet/TUI/deploy
./deploy-agent.sh cpu-nat-094 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'
./deploy-gateway.sh cpu-nat-220
```
