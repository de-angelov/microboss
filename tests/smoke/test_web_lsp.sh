#!/usr/bin/env bash
# Verify web server routes start lazily, select correctly, and reuse processes.

set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-web-lsp.XXXXXX") || exit 1
SOCKET="mb-weblsp-$$"
SESSION="mb-weblsp-$$"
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
        with open(os.environ["WEB_LSP_LOG"], "a") as stream:
            stream.write(os.path.basename(sys.argv[0]) + "\n")
        body = json.dumps({"jsonrpc":"2.0", "id":message["id"], "result":{"capabilities":{}}}).encode()
        sys.stdout.buffer.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-lsp"

# Verify production commands and filetype routing before substituting the fake.
python3 - "$TMP/config/settings.json" "$TMP/fake-lsp" <<'PY'
import json, sys
path, server = sys.argv[1:]
with open(path) as stream:
    settings = json.load(stream)
routes = dict(item.split("=", 1) for item in settings["lsp.server"].split(","))
expected = {
    "typescript": "typescript-language-server --stdio",
    "javascript": "typescript-language-server --stdio",
    "jsx": "typescript-language-server --stdio",
    "funscript": "funscript-lsp",
    "html": "vscode-html-language-server --stdio",
    "css": "vscode-css-language-server --stdio",
    "scss": "vscode-css-language-server --stdio",
    "json": "vscode-json-language-server --stdio",
    "jsonc": "vscode-json-language-server --stdio",
}
if routes != expected:
    raise SystemExit("unexpected lsp.server mappings: " + repr(routes))
settings["lsp.server"] = settings["lsp.server"].replace("typescript-language-server", server).replace("funscript-lsp", server).replace("vscode-html-language-server", server).replace("vscode-css-language-server", server).replace("vscode-json-language-server", server)
with open(path, "w") as stream:
    json.dump(settings, stream)
PY

MICRO_BIN=$(command -v micro)
export WEB_LSP_LOG="$TMP/server-starts.log"
mkdir -p "$TMP/project/angular/src" "$TMP/fakebin"
touch "$TMP/project/idle.txt" "$TMP/project/site.html" "$TMP/project/site.css" "$TMP/project/site.scss" \
    "$TMP/project/package.json" "$TMP/project/settings.jsonc"
touch "$TMP/project/angular/angular.json" "$TMP/project/angular/src/app.component.html"
printf '{"dependencies":{"@angular/core":"21.2.0"}}\n' > "$TMP/project/angular/package.json"
printf "@Component({templateUrl: './app.component.html'})\nexport class App {}\n" > "$TMP/project/angular/src/app.component.ts"
ln -s "$TMP/fake-lsp" "$TMP/fakebin/ngserver"
export PATH="$TMP/fakebin:$PATH" MICROBOSS_DATA="$TMP"

start_editor() {
    tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
        "cd '$TMP/project' && WEB_LSP_LOG='$WEB_LSP_LOG' '$MICRO_BIN' -config-dir '$TMP/config' $*"
}
wait_for_start() {
    for _ in $(seq 1 80); do
        [ -f "$WEB_LSP_LOG" ] && [ "$(wc -l < "$WEB_LSP_LOG")" -ge "$1" ] && return 0
        tmux -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || return 1
        sleep 0.1
    done
    return 1
}

start_editor "$TMP/project/idle.txt"
sleep 0.5
if [ -e "$WEB_LSP_LOG" ]; then
    printf 'not ok - web LSP servers remain lazy for plain text\n' >&2
    exit 1
fi
printf 'ok - web LSP servers remain lazy for plain text\n'
tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true

for file in site.html site.css site.scss package.json settings.jsonc; do
    : > "$WEB_LSP_LOG"
    start_editor "$TMP/project/$file"
    if wait_for_start 1 && [ "$(wc -l < "$WEB_LSP_LOG")" -eq 1 ]; then
        printf 'ok - fake server starts once for %s\n' "$file"
    else
        printf 'not ok - fake server starts for %s\n' "$file" >&2
        tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
        exit 1
    fi
    tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true
done

# An explicitly associated Angular template must start ngserver only. This
# prevents duplicate HTML diagnostics from the ordinary HTML server.
: > "$WEB_LSP_LOG"
start_editor "$TMP/project/angular/src/app.component.html"
if wait_for_start 1 && [ "$(wc -l < "$WEB_LSP_LOG")" -eq 1 ] && [ "$(basename "$(cat "$WEB_LSP_LOG")")" = ngserver ]; then
    printf 'ok - Angular component template starts ngserver without HTML server\n'
else
    printf 'not ok - Angular component template starts only ngserver\n' >&2
    tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
    exit 1
fi
tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true

# Opening two CSS buffers in the same editor and root should share one server.
: > "$WEB_LSP_LOG"
start_editor "$TMP/project/site.css '$TMP/project/site.scss'"
if wait_for_start 1 && [ "$(wc -l < "$WEB_LSP_LOG")" -eq 1 ]; then
    printf 'ok - CSS and SCSS reuse one server for the project root\n'
else
    printf 'not ok - CSS and SCSS reuse one server for the project root\n' >&2
    tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
    exit 1
fi
printf 'CSS and JSON LSP smoke test passed\n'
