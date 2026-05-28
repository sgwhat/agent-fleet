#!/usr/bin/env bash
set -euo pipefail

STATE_DIR="${STATE_DIR:-/tmp/zellij-web-show}"
HOST_NAME="${HOST_NAME:-$(hostname -s 2>/dev/null || hostname)}"
BASE_PORT="${BASE_PORT:-18082}"
INDEX_PORT="${INDEX_PORT:-18080}"
UPDATE_INTERVAL="${UPDATE_INTERVAL:-5}"
CONTAINER_PATTERN="${CONTAINER_PATTERN:-^(tb-plus-run|terminal-bench-docker|harbor-docker|openclaw)-[0-9]+$}"
HOST_IP="${HOST_IP:-$(ip route get 1.1.1.1 2>/dev/null | awk '/ src /{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}')}"
if [[ -z "${HOST_IP:-}" ]]; then
  HOST_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
fi

mkdir -p "$STATE_DIR/tokens"

container_port() {
  local name="$1" suffix
  suffix="${name##*-}"
  if [[ "$suffix" =~ ^[0-9]+$ ]]; then
    echo $((BASE_PORT + suffix - 1))
  else
    echo "$BASE_PORT"
  fi
}

host_san_csv() {
  local sans="IP:127.0.0.1,DNS:localhost"
  local ip
  for ip in $(hostname -I 2>/dev/null); do
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
    sans="${sans},IP:${ip}"
  done
  if [[ -n "${HOST_IP:-}" && "$sans" != *"IP:${HOST_IP}"* ]]; then
    sans="${sans},IP:${HOST_IP}"
  fi
  echo "$sans"
}

discover_containers() {
  docker ps --format '{{.Names}}' | grep -E "$CONTAINER_PATTERN" | sort -V || true
}

host_port_listening() {
  local port="$1"
  ss -ltn 2>/dev/null | awk -v port=":$port" '$4 ~ port "$" {found=1} END {exit !found}'
}

ensure_container_web() {
  local container="$1" port="$2" token_file="$STATE_DIR/tokens/${container}.token"
  local sans token output
  sans="$(host_san_csv)"

  if ! docker exec "$container" bash -lc 'command -v zellij >/dev/null 2>&1'; then
    return 0
  fi

  docker exec "$container" bash -lc "
    set -e
    mkdir -p /root/.config/zellij/certs
    if [ ! -s /root/.config/zellij/certs/cert.pem ] || [ ! -s /root/.config/zellij/certs/key.pem ]; then
      openssl req -x509 -newkey rsa:2048 -sha256 -nodes \
        -keyout /root/.config/zellij/certs/key.pem \
        -out /root/.config/zellij/certs/cert.pem \
        -days 365 \
        -subj '/CN=${HOST_IP:-localhost}' \
        -addext 'subjectAltName=${sans}' >/dev/null 2>&1
    fi
  "

  # Do not connect to Zellij Web for health checks: even a lightweight probe can
  # create a random session. Inspect the listening socket from inside the
  # container instead.
  if ! docker exec "$container" bash -lc "ss -ltn 2>/dev/null | grep -qE '(^|[[:space:]])0\\.0\\.0\\.0:${port}[[:space:]]|(^|[[:space:]])127\\.0\\.0\\.1:${port}[[:space:]]|(^|[[:space:]])\\*:${port}[[:space:]]'"; then
    docker exec "$container" bash -lc "
      zellij options --web-server true --web-sharing on >/dev/null 2>&1 || true
      before_sessions=\$(mktemp)
      zellij list-sessions --no-formatting 2>/dev/null | sed 's/ \\[.*//' > \"\$before_sessions\" || true
      zellij web --stop >/dev/null 2>&1 || true
      zellij web --start --daemonize \
        --ip 0.0.0.0 \
        --port ${port} \
        --cert /root/.config/zellij/certs/cert.pem \
        --key /root/.config/zellij/certs/key.pem >/dev/null
      zellij list-sessions --no-formatting 2>/dev/null | while IFS= read -r line; do
        [ -n \"\$line\" ] || continue
        name=\"\${line%% [*}\"
        if ! grep -Fxq \"\$name\" \"\$before_sessions\"; then
          zellij delete-session --force \"\$name\" >/dev/null 2>&1 || true
        fi
      done
      rm -f \"\$before_sessions\"
    "
  fi

  if [[ ! -s "$token_file" ]]; then
    output="$(docker exec "$container" bash -lc 'zellij web --create-token' 2>/dev/null || true)"
    token="$(printf '%s\n' "$output" | sed -nE 's/^token_[^:]*:[[:space:]]*([0-9A-Fa-f-]{36}).*/\1/p' | tail -1)"
    if [[ -n "$token" ]]; then
      printf '%s\n' "$token" > "$token_file"
      chmod 600 "$token_file"
    fi
  fi
}

container_sessions_json() {
  local container="$1"
  # --short drops the EXITED marker, so parse the unformatted output and hide
  # sessions that Zellij can only resurrect rather than actively serve.
  docker exec "$container" bash -lc 'zellij list-sessions --no-formatting 2>/dev/null || true' \
    | python3 -c 'import json,sys; print(json.dumps([line.split(" [", 1)[0].strip() for line in sys.stdin if line.strip() and "(EXITED" not in line]))'
}

write_status() {
  local now container port sessions first=true tmp
  now="$(date -Is)"
  tmp="$STATE_DIR/status.json.$$.tmp"
  {
    printf '{\n'
    printf '  "updated_at": %s,\n' "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$now")"
    printf '  "host_name": %s,\n' "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "${HOST_NAME:-}")"
    printf '  "host_ip": %s,\n' "$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "${HOST_IP:-}")"
    printf '  "containers": [\n'
    for container in $(discover_containers); do
      port="$(container_port "$container")"
      ensure_container_web "$container" "$port" || true
      if host_port_listening "$port"; then
        sessions="$(container_sessions_json "$container")"
      else
        sessions="[]"
      fi
      if [[ "$first" == true ]]; then first=false; else printf ',\n'; fi
      python3 - "$container" "$port" "$sessions" <<'PY'
import json, sys
name, port, sessions = sys.argv[1], int(sys.argv[2]), json.loads(sys.argv[3])
print(json.dumps({
    "name": name,
    "port": port,
    "sessions": sessions,
    "token_type": "normal",
}, ensure_ascii=True, indent=4))
PY
    done
    printf '\n  ]\n'
    printf '}\n'
  } > "$tmp"
  mv "$tmp" "$STATE_DIR/status.json"
}

write_index() {
  cat > "$STATE_DIR/index.html" <<'HTML'
<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Zellij Web Show</title>
  <style>
    body { font-family: ui-sans-serif, system-ui, sans-serif; margin: 24px; background: #f7f4ed; color: #1f2933; }
    h1 { margin-bottom: 4px; }
    .muted { color: #667085; }
    .host { background: #fffaf0; border: 1px solid #dfd2bd; border-radius: 18px; padding: 18px; margin: 18px 0; box-shadow: 0 4px 18px rgba(0,0,0,.04); }
    .docker { background: white; border: 1px solid #e4ded2; border-radius: 14px; padding: 14px; margin: 14px 0; }
    .docker h3 { margin: 0 0 8px; }
    a { color: #0f766e; text-decoration: none; }
    a:hover { text-decoration: underline; }
    ul { line-height: 1.8; }
  </style>
</head>
<body>
  <h1>Zellij Web Show</h1>
  <div id="meta" class="muted">loading...</div>
  <div id="content"></div>
  <script>
    async function refresh() {
      const res = await fetch('status.json?ts=' + Date.now());
      const data = await res.json();
      document.getElementById('meta').textContent = `Updated: ${data.updated_at}`;
      const containers = data.containers.map(c => {
        const sessions = c.sessions.length ? c.sessions.map(s => {
          const href = `/go/${encodeURIComponent(data.host_name || data.host_ip)}/${encodeURIComponent(c.name)}/${encodeURIComponent(s)}`;
          return `<li><a href="${href}" target="_blank">${s}</a></li>`;
        }).join('') : '<li class="muted">No sessions discovered</li>';
        return `<div class="docker">
          <h3>${c.name}</h3>
          <ul>${sessions}</ul>
        </div>`;
      }).join('');
      document.getElementById('content').innerHTML = `<section class="host">
        <h2>${data.host_name || data.host_ip}</h2>
        ${containers || '<div class="muted">No containers discovered</div>'}
      </section>`;
    }
    refresh();
    setInterval(refresh, 5000);
  </script>
</body>
</html>
HTML
}

serve_index() {
  if [[ -s "$STATE_DIR/http.pid" ]] && kill -0 "$(cat "$STATE_DIR/http.pid")" 2>/dev/null; then
    return 0
  fi
  STATE_DIR="$STATE_DIR" HOST_IP="$HOST_IP" INDEX_PORT="$INDEX_PORT" python3 - <<'PY' >/tmp/zellij-web-show-http.log 2>&1 &
import http.server
import json
import os
import ssl
import urllib.parse
import urllib.request

STATE_DIR = os.environ["STATE_DIR"]
HOST_IP = os.environ.get("HOST_IP", "127.0.0.1")
INDEX_PORT = int(os.environ.get("INDEX_PORT", "18080"))


def read_status():
    with open(os.path.join(STATE_DIR, "status.json"), "r", encoding="utf-8") as f:
        return json.load(f)


def read_file(name):
    with open(os.path.join(STATE_DIR, name), "rb") as f:
        return f.read()


def login_session_token(container, port):
    token_path = os.path.join(STATE_DIR, "tokens", f"{container}.token")
    with open(token_path, "r", encoding="utf-8") as f:
        auth_token = f.read().strip()
    body = json.dumps({"auth_token": auth_token, "remember_me": False}).encode()
    req = urllib.request.Request(
        f"https://{HOST_IP}:{port}/command/login",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    ctx = ssl._create_unverified_context()
    with urllib.request.urlopen(req, context=ctx, timeout=10) as resp:
        cookies = resp.headers.get_all("Set-Cookie") or []
    for cookie in cookies:
        for part in cookie.split(";"):
            part = part.strip()
            if part.startswith("session_token="):
                return part.split("=", 1)[1]
    raise RuntimeError("Zellij login did not return session_token")


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print("%s - - [%s] %s" % (self.address_string(), self.log_date_time_string(), fmt % args), flush=True)

    def send_bytes(self, status, content, content_type):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(content)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        if path == "/":
            return self.send_bytes(200, read_file("index.html"), "text/html; charset=utf-8")
        if path == "/status.json":
            return self.send_bytes(200, read_file("status.json"), "application/json")
        if path.startswith("/go/"):
            return self.handle_go(path)
        self.send_error(404)

    def handle_go(self, path):
        parts = [urllib.parse.unquote(p) for p in path.split("/") if p]
        if len(parts) != 4 or parts[0] != "go":
            return self.send_error(404)
        _, host, container, session = parts
        status = read_status()
        known_host = status.get("host_name") or status.get("host_ip")
        if host != known_host and host != status.get("host_ip"):
            return self.send_error(404, "unknown host")
        match = None
        for item in status.get("containers", []):
            if item.get("name") == container:
                match = item
                break
        if not match or session not in match.get("sessions", []):
            return self.send_error(404, "unknown session")
        try:
            session_token = login_session_token(container, int(match["port"]))
        except Exception as exc:
            return self.send_error(502, f"zellij login failed: {exc}")
        prefix = f"/z/{urllib.parse.quote(host)}/{urllib.parse.quote(container)}/"
        target = prefix + urllib.parse.quote(session)
        forwarded_proto = self.headers.get("X-Forwarded-Proto", "")
        secure_attr = "; Secure" if forwarded_proto.lower() == "https" else ""
        self.send_response(302)
        self.send_header("Location", target)
        self.send_header("Set-Cookie", f"session_token={session_token}; Path={prefix}; HttpOnly{secure_attr}; SameSite=Strict")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()


http.server.ThreadingHTTPServer(("0.0.0.0", INDEX_PORT), Handler).serve_forever()
PY
  echo $! > "$STATE_DIR/http.pid"
}

start_loop() {
  if [[ -s "$STATE_DIR/update.pid" ]] && kill -0 "$(cat "$STATE_DIR/update.pid")" 2>/dev/null; then
    return 0
  fi
  nohup "$0" loop >/dev/null 2>&1 &
  echo $! > "$STATE_DIR/update.pid"
}

stop_all() {
  for pidfile in "$STATE_DIR/http.pid" "$STATE_DIR/update.pid"; do
    if [[ -s "$pidfile" ]]; then
      kill "$(cat "$pidfile")" >/dev/null 2>&1 || true
      rm -f "$pidfile"
    fi
  done
  for container in $(discover_containers); do
    docker exec "$container" bash -lc 'zellij web --stop >/dev/null 2>&1 || true' || true
  done
}

cmd="${1:-update}"
case "$cmd" in
  update)
    write_status
    write_index
    ;;
  serve)
    write_index
    serve_index
    echo "http://${HOST_IP}:${INDEX_PORT}/"
    ;;
  start)
    write_status
    write_index
    serve_index
    start_loop
    echo "index: http://${HOST_IP}:${INDEX_PORT}/"
    ;;
  loop)
    while true; do
      "$0" update >>"$STATE_DIR/update.log" 2>&1 || true
      sleep "$UPDATE_INTERVAL"
    done
    ;;
  stop)
    stop_all
    ;;
  status)
    cat "$STATE_DIR/status.json"
    ;;
  *)
    echo "usage: $0 {start|stop|update|serve|status}" >&2
    exit 2
    ;;
esac
