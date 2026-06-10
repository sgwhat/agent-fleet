#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <host> <script-file>" >&2
  echo "example: $0 cpu-nat-121 '../Nginx/scripts/zellij_web_show.cpu-nat-*.sh'" >&2
  exit 2
fi

host="$1"
script="$2"
gateway_user="${GATEWAY_SSH_USER:-ubuntu}"
gateway_home="${GATEWAY_HOME:-/home/$gateway_user}"
remote_dir="${REMOTE_DIR:-$gateway_home/zellij-web-show}"

if [[ ! -f "$script" ]]; then
  echo "script not found: $script" >&2
  exit 1
fi

stamp="$(date +%Y%m%d-%H%M%S)"
scp "$script" "${gateway_user}@${host}:/tmp/zellij_web_show.sh"
ssh -o BatchMode=yes "${gateway_user}@${host}" "
  set -e
  mkdir -p '$remote_dir' || sudo -n mkdir -p '$remote_dir'
  if [ -f '$remote_dir/zellij_web_show.sh' ]; then
    cp '$remote_dir/zellij_web_show.sh' '$remote_dir/zellij_web_show.sh.bak.${stamp}' || sudo -n cp '$remote_dir/zellij_web_show.sh' '$remote_dir/zellij_web_show.sh.bak.${stamp}'
  fi
  install -m 755 /tmp/zellij_web_show.sh '$remote_dir/zellij_web_show.sh' || sudo -n install -m 755 /tmp/zellij_web_show.sh '$remote_dir/zellij_web_show.sh'
  '$remote_dir/zellij_web_show.sh' start >/tmp/zellij-web-show-start.log 2>&1 || sudo -n '$remote_dir/zellij_web_show.sh' start >/tmp/zellij-web-show-start.log 2>&1
  '$remote_dir/zellij_web_show.sh' update || sudo -n '$remote_dir/zellij_web_show.sh' update
  curl -fsS http://127.0.0.1:18080/status.json
"
