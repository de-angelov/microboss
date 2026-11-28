#!/usr/bin/env bash
# Verify all configured servers start with the nearest project root URI.

set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-dispatch.XXXXXX") || exit 1
SOCKET="mb-dispatch-$$"
SESSION="mb-dispatch-$$"
cleanup() { tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
mkdir -p "$HOME" "$TMP/workspace/nested project/src"
cp -a "$REPO_ROOT/config" "$TMP/config"
touch "$TMP/workspace/nested project/tsconfig.json" "$TMP/workspace/nested project/src/app.ts"
cat > "$TMP/fake-lsp" <<'PY'
#!/usr/bin/env python3
import json, os, sys
log = os.environ["DISPATCH_LOG"]
while True:
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            raise SystemExit
        if line in (b"\r\n", b"\n"):
            break
        key, value = line.decode().split(":", 1)
        headers[key.lower()] = value.strip()
    message = json.loads(sys.stdin.buffer.read(int(headers["content-length"])))
    if message.get("method") == "initialize":
        with open(log, "a") as stream:
            stream.write(sys.argv[1] + " " + message["params"]["rootUri"] + "\n")
        body = json.dumps({"jsonrpc":"2.0", "id":message["id"], "result":{"capabilities":{}}}).encode()
        sys.stdout.buffer.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-lsp"
python3 - "$TMP/config/settings.json" "$TMP/fake-lsp" <<'PY'
import json, sys
path, server = sys.argv[1:]
with open(path) as stream: settings = json.load(stream)
settings["lsp.server"] = f"typescript={server} first,typescript={server} second"
with open(path, "w") as stream: json.dump(settings, stream)
PY

MICRO_BIN=$(command -v micro)
export DISPATCH_LOG="$TMP/initialize-root.log"
expected="file://$TMP/workspace/nested%20project"
tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
    "cd '$TMP' && DISPATCH_LOG='$DISPATCH_LOG' '$MICRO_BIN' -config-dir '$TMP/config' '$TMP/workspace/nested project/src/app.ts'"
found=0
for _ in $(seq 1 80); do
    if [ -f "$DISPATCH_LOG" ] && [ "$(wc -l < "$DISPATCH_LOG")" -ge 2 ]; then found=1; break; fi
    tmux -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || break
    sleep 0.1
done
if [ "$found" -eq 1 ] && [ "$(wc -l < "$DISPATCH_LOG")" -eq 2 ] && [ "$(sort -u "$DISPATCH_LOG" | wc -l)" -eq 2 ] && [ "$(awk '{print $2}' "$DISPATCH_LOG" | sort -u | wc -l)" -eq 1 ] && [ "$(awk 'NR == 1 {print $2}' "$DISPATCH_LOG")" = "$expected" ]; then
    printf 'ok - distinct servers receive escaped nested project root URI\n'
else
    printf 'not ok - distinct servers receive escaped nested project root URI\nexpected two lines of: %s\nactual: %s\n' \
        "$expected" "$(cat "$DISPATCH_LOG" 2>/dev/null || true)" >&2
    tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
    cat "$HOME/.cache/micro/log.txt" >&2 2>/dev/null || true
    exit 1
fi
