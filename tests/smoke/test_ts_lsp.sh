#!/usr/bin/env bash
# Verify the configured TypeScript, JavaScript, JSX, and FunScript routes start lazily.

set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-ts-lsp.XXXXXX") || exit 1
SOCKET="mb-tslsp-$$"
SESSION="mb-tslsp-$$"
cleanup() { tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
mkdir -p "$HOME" "$TMP/project"
cp -a "$REPO_ROOT/config" "$TMP/config"

cat > "$TMP/fake-lsp" <<'PY'
#!/usr/bin/env python3
import json, os, sys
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
        with open(os.environ["TS_LSP_LOG"], "a") as stream:
            stream.write("started\n")
        body = json.dumps({"jsonrpc":"2.0", "id":message["id"], "result":{"capabilities":{}}}).encode()
        sys.stdout.buffer.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-lsp"

# Keep the production route keys and arguments under test, replacing only the
# executable names so the test never needs the real language servers.
python3 - "$TMP/config/settings.json" "$TMP/fake-lsp" <<'PY'
import json, sys
path, server = sys.argv[1:]
with open(path) as stream:
    settings = json.load(stream)
expected = "typescript=typescript-language-server --stdio,javascript=typescript-language-server --stdio,jsx=typescript-language-server --stdio,funscript=funscript-lsp"
if settings.get("lsp.server") != expected:
    raise SystemExit("unexpected lsp.server mapping: " + str(settings.get("lsp.server")))
settings["lsp.server"] = settings["lsp.server"].replace("typescript-language-server", server).replace("funscript-lsp", server)
with open(path, "w") as stream:
    json.dump(settings, stream)
PY

MICRO_BIN=$(command -v micro)
export TS_LSP_LOG="$TMP/server-starts.log"
touch "$TMP/project/idle.txt" "$TMP/project/app.ts" "$TMP/project/app.js" "$TMP/project/app.jsx" "$TMP/project/app.fun"

start_editor() {
    local file=$1
    tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
        "cd '$TMP/project' && TS_LSP_LOG='$TS_LSP_LOG' '$MICRO_BIN' -config-dir '$TMP/config' '$TMP/project/$file'"
}
wait_for_start() {
    for _ in $(seq 1 80); do
        [ -f "$TS_LSP_LOG" ] && [ "$(wc -l < "$TS_LSP_LOG")" -ge 1 ] && return 0
        tmux -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || return 1
        sleep 0.1
    done
    return 1
}

# An unrelated buffer must not start any server.
start_editor idle.txt
sleep 0.5
if [ -e "$TS_LSP_LOG" ]; then
    printf 'not ok - LSP server remains lazy for plain text\n' >&2
    exit 1
fi
printf 'ok - LSP server remains lazy for plain text\n'
tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true

for file in app.ts app.js app.jsx app.fun; do
    : > "$TS_LSP_LOG"
    start_editor "$file"
    if wait_for_start && [ "$(wc -l < "$TS_LSP_LOG")" -eq 1 ]; then
        printf 'ok - fake server starts for %s\n' "$file"
    else
        printf 'not ok - fake server starts once for %s\n' "$file" >&2
        tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
        cat "$HOME/.cache/micro/log.txt" >&2 2>/dev/null || true
        exit 1
    fi
    tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true
done
