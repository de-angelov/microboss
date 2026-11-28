#!/usr/bin/env bash
# Verify didOpen language IDs through a fake LSP server.

set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-language-id.XXXXXX") || exit 1
SOCKET="mb-langid-$$"
SESSION="mb-langid-$$"
cleanup() { tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
mkdir -p "$HOME" "$TMP/project"
cp -a "$REPO_ROOT/config" "$TMP/config"
cat > "$TMP/fake-lsp" <<'PY'
#!/usr/bin/env python3
import json, os, sys
log = os.environ["LANGUAGE_ID_LOG"]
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
    if message.get("method") == "textDocument/didOpen":
        with open(log, "a") as stream:
            stream.write(message["params"]["textDocument"]["languageId"] + "\n")
    elif message.get("method") == "initialize":
        body = json.dumps({"jsonrpc":"2.0", "id":message["id"], "result":{"capabilities":{}}}).encode()
        sys.stdout.buffer.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-lsp"
python3 - "$TMP/config/settings.json" "$TMP/fake-lsp" <<'PY'
import json, sys
path, server = sys.argv[1:]
with open(path) as stream: settings = json.load(stream)
settings["lsp.server"] = f"typescript={server},javascript={server},typescriptreact={server},javascriptreact={server},jsx={server},funscript={server}"
with open(path, "w") as stream: json.dump(settings, stream)
PY
MICRO_BIN=$(command -v micro)
export LANGUAGE_ID_LOG="$TMP/language-ids.log"
touch "$TMP/project/app.tsx" "$TMP/project/app.jsx" "$TMP/project/app.fun"

for expected in typescriptreact javascriptreact funscript; do
    case "$expected" in
        typescriptreact) file=app.tsx ;;
        javascriptreact) file=app.jsx ;;
        funscript) file=app.fun ;;
    esac
    : > "$LANGUAGE_ID_LOG"
    tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
        "cd '$TMP/project' && LANGUAGE_ID_LOG='$LANGUAGE_ID_LOG' '$MICRO_BIN' -config-dir '$TMP/config' '$TMP/project/$file'"
    found=0
    for _ in $(seq 1 80); do
        if [ -f "$LANGUAGE_ID_LOG" ] && grep -Fxq "$expected" "$LANGUAGE_ID_LOG"; then found=1; break; fi
        sleep 0.1
    done
    if [ "$found" -ne 1 ]; then
        printf 'not ok - fake server receives %s for %s\n' "$expected" "$file" >&2
        cat "$LANGUAGE_ID_LOG" >&2 2>/dev/null || true
        tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
        cat "$HOME/.cache/micro/log.txt" >&2 2>/dev/null || true
        exit 1
    fi
    printf 'ok - fake server receives %s for %s\n' "$expected" "$file"
    tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true
done
