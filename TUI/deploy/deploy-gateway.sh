#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tui_dir="$(cd "$script_dir/.." && pwd)"
repo_root="$(cd "$tui_dir/.." && pwd)"

# Load shared site configuration (committed template; see config.env), then
# private overrides/secrets (config.local.env, git-ignored) which override it.
# Caller-provided env wins over both files: snapshot it, re-apply after sourcing.
__caller_env="$(export -p)"
if [ -f "$repo_root/config.env" ]; then
  set -a
  # shellcheck source=/dev/null
  . "$repo_root/config.env"
  set +a
fi
if [ -f "$repo_root/config.local.env" ]; then
  set -a
  # shellcheck source=/dev/null
  . "$repo_root/config.local.env"
  set +a
fi
eval "$__caller_env"
unset __caller_env

gateway_host="${1:-gateway-host}"
gateway_user="${GATEWAY_SSH_USER:-ubuntu}"
gateway_home="${GATEWAY_HOME:-/home/$gateway_user}"
remote_dir="${REMOTE_DIR:-$gateway_home/zellij-gateway}"
nginx_image="${NGINX_IMAGE:-nginx:latest}"
public_port="${PUBLIC_PORT:-8082}"

stamp="$(date +%Y%m%d-%H%M%S)"
nginx_conf="${NGINX_CONF:-$tui_dir/Nginx/config/nginx.conf}"
dashboard_index="${DASHBOARD_INDEX:-$tui_dir/Dashboard/index.html}"
dashboard_config="${DASHBOARD_CONFIG:-$tui_dir/Dashboard/dashboard-config.example.json}"

scp "$nginx_conf" "${gateway_user}@${gateway_host}:/tmp/tui-nginx.conf"
scp "$dashboard_index" "${gateway_user}@${gateway_host}:/tmp/tui-index.html"
scp "$dashboard_config" "${gateway_user}@${gateway_host}:/tmp/tui-dashboard-config.json"

ssh -o BatchMode=yes "${gateway_user}@${gateway_host}" "
  set -e
  mkdir -p '$remote_dir'
  if [ -f '$remote_dir/nginx.conf' ]; then
    cp '$remote_dir/nginx.conf' '$remote_dir/nginx.conf.bak.${stamp}'
  fi
  if [ -f '$remote_dir/index.html' ]; then
    cp '$remote_dir/index.html' '$remote_dir/index.html.bak.${stamp}'
  fi
  if [ -f '$remote_dir/dashboard-config.json' ]; then
    cp '$remote_dir/dashboard-config.json' '$remote_dir/dashboard-config.json.bak.${stamp}'
  fi
  install -m 644 /tmp/tui-nginx.conf '$remote_dir/nginx.conf'
  install -m 644 /tmp/tui-index.html '$remote_dir/index.html'
  install -m 644 /tmp/tui-dashboard-config.json '$remote_dir/dashboard-config.json'

  if [ ! -s ${gateway_home}/.config/zellij/certs/cert.pem ] || [ ! -s ${gateway_home}/.config/zellij/certs/key.pem ]; then
    mkdir -p ${gateway_home}/.config/zellij/certs
    openssl req -x509 -newkey rsa:2048 -sha256 -nodes \
      -keyout ${gateway_home}/.config/zellij/certs/key.pem \
      -out ${gateway_home}/.config/zellij/certs/cert.pem \
      -days 365 \
      -subj '/CN=tui-gateway' >/dev/null 2>&1
  fi

  if [ -s '$remote_dir/dashboard.pid' ] && kill -0 \"\$(cat '$remote_dir/dashboard.pid')\" 2>/dev/null; then
    :
  else
    nohup python3 -m http.server 18078 --bind 127.0.0.1 --directory '$remote_dir' >/dev/null 2>&1 &
    echo \$! > '$remote_dir/dashboard.pid'
  fi

  if docker ps -a --format '{{.Names}}' | grep -Fxq zellij-gateway-nginx; then
    docker restart zellij-gateway-nginx >/dev/null
  else
    docker run -d --name zellij-gateway-nginx --network host --restart unless-stopped \
      -v '$remote_dir/nginx.conf:/etc/nginx/nginx.conf:ro' \
      -v '${gateway_home}/.config/zellij/certs:/certs:ro' \
      '$nginx_image' >/dev/null
  fi

  docker exec zellij-gateway-nginx nginx -t
  docker exec zellij-gateway-nginx nginx -s reload || true
  curl -fsS http://127.0.0.1:${public_port}/ | head -20
"
