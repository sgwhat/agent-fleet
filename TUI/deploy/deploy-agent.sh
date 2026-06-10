#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"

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

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <host> <script-file>" >&2
  echo "example: $0 host-1 '../Nginx/scripts/zellij_web_show.host-1.sh'" >&2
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
