#!/usr/bin/env bash
set -euo pipefail

gateway_host="${1:-cpu-nat-220}"
remote_dir="${REMOTE_DIR:-/home/siisyslab/zellij-gateway}"
nginx_image="${NGINX_IMAGE:-docker-qb.sii.edu.cn/inspire-studio/nginx:latest}"
public_port="${PUBLIC_PORT:-8082}"

stamp="$(date +%Y%m%d-%H%M%S)"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tui_dir="$(cd "$script_dir/.." && pwd)"
nginx_conf="${NGINX_CONF:-$tui_dir/Nginx/config/nginx.conf}"
dashboard_index="${DASHBOARD_INDEX:-$tui_dir/Dashboard/index.html}"

scp "$nginx_conf" "siisyslab@${gateway_host}:/tmp/tui-nginx.conf"
scp "$dashboard_index" "siisyslab@${gateway_host}:/tmp/tui-index.html"

ssh -o BatchMode=yes "siisyslab@${gateway_host}" "
  set -e
  mkdir -p '$remote_dir'
  if [ -f '$remote_dir/nginx.conf' ]; then
    cp '$remote_dir/nginx.conf' '$remote_dir/nginx.conf.bak.${stamp}'
  fi
  if [ -f '$remote_dir/index.html' ]; then
    cp '$remote_dir/index.html' '$remote_dir/index.html.bak.${stamp}'
  fi
  install -m 644 /tmp/tui-nginx.conf '$remote_dir/nginx.conf'
  install -m 644 /tmp/tui-index.html '$remote_dir/index.html'

  if [ ! -s /home/siisyslab/.config/zellij/certs/cert.pem ] || [ ! -s /home/siisyslab/.config/zellij/certs/key.pem ]; then
    mkdir -p /home/siisyslab/.config/zellij/certs
    openssl req -x509 -newkey rsa:2048 -sha256 -nodes \
      -keyout /home/siisyslab/.config/zellij/certs/key.pem \
      -out /home/siisyslab/.config/zellij/certs/cert.pem \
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
      -v '/home/siisyslab/.config/zellij/certs:/certs:ro' \
      '$nginx_image' >/dev/null
  fi

  docker exec zellij-gateway-nginx nginx -t
  docker exec zellij-gateway-nginx nginx -s reload || true
  curl -fsS http://127.0.0.1:${public_port}/ | head -20
"
