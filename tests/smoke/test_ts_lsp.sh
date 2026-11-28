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
servers = dict(entry.split("=", 1) for entry in settings.get("lsp.server", "").split(","))
expected = {
    "typescript":"typescript-language-server --stdio",
    "javascript":"typescript-language-server --stdio",
    "jsx":"typescript-language-server --stdio",
    "funscript":"funscript-lsp",
}
if any(servers.get(language) != command for language, command in expected.items()):
    raise SystemExit("unexpected lsp.server mappings: " + str(servers))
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

# Exercise the pinned real TypeScript server against a disposable copy of a
# small React project. The checked-in fixture is never opened or modified.
TOOLCHAIN_BIN="$REPO_ROOT/tools/node_modules/.bin"
TS_SERVER="$TOOLCHAIN_BIN/typescript-language-server"
if [ ! -x "$TS_SERVER" ]; then
    printf 'missing pinned TypeScript language server: %s\n' "$TS_SERVER" >&2
    exit 1
fi
mkdir -p "$TMP/react-project"
FIXTURE_HASH=$(shasum -a 256 "$REPO_ROOT/tests/fixtures/react-ts/App.tsx" "$REPO_ROOT/tests/fixtures/react-ts/tsconfig.json")
cp -a "$REPO_ROOT/tests/fixtures/react-ts/." "$TMP/react-project/"
PATH="$TOOLCHAIN_BIN:$PATH"
export PATH
python3 - "$TS_SERVER" "$TMP/react-project" <<'PY' || exit $?
import json, os, pathlib, select, subprocess, sys

server, project = sys.argv[1:]
source = pathlib.Path(project, "App.tsx")
uri = source.as_uri()
text = source.read_text()
proc = subprocess.Popen(
    [server, "--stdio"], cwd=project, stdin=subprocess.PIPE,
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=False,
)
next_id = 0

def send(message):
    body = json.dumps(message).encode()
    proc.stdin.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
    proc.stdin.flush()

def receive(timeout=15):
    ready, _, _ = select.select([proc.stdout], [], [], timeout)
    if not ready:
        raise RuntimeError("timed out waiting for TypeScript language server")
    headers = {}
    while True:
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError("TypeScript language server exited: " + proc.stderr.read().decode(errors="replace"))
        if line in (b"\r\n", b"\n"):
            break
        key, value = line.decode().split(":", 1)
        headers[key.lower()] = value.strip()
    return json.loads(proc.stdout.read(int(headers["content-length"])))

try:
    next_id += 1
    send({"jsonrpc":"2.0", "id":next_id, "method":"initialize", "params":{
        "processId":os.getpid(), "rootUri":pathlib.Path(project).as_uri(),
        "capabilities":{"textDocument":{"completion":{"completionItem":{"snippetSupport":False}}}},
        "workspaceFolders":[{"uri":pathlib.Path(project).as_uri(), "name":"react-ts"}],
    }})
    while True:
        initialized = receive()
        if initialized.get("id") == next_id:
            break
    send({"jsonrpc":"2.0", "method":"initialized", "params":{}})
    send({"jsonrpc":"2.0", "method":"textDocument/didOpen", "params":{
        "textDocument":{"uri":uri, "languageId":"typescriptreact", "version":1, "text":text},
    }})
    def request(method, params):
        global next_id
        next_id += 1
        request_id = next_id
        send({"jsonrpc":"2.0", "id":request_id, "method":method, "params":params})
        while True:
            response = receive()
            if response.get("id") == request_id:
                if "error" in response:
                    raise RuntimeError(method + " failed: " + repr(response["error"]))
                return response.get("result")

    text_document = {"textDocument":{"uri":uri}}
    result = request("textDocument/completion", {
        **text_document, "position":{"line":1, "character":21},
    }) or {}
    items = result.get("items", result) if isinstance(result, dict) else result
    if not any(item.get("label") == "greeting" for item in items):
        raise RuntimeError("completion response did not include greeting: " + repr(items))
    position = {**text_document, "position":{"line":1, "character":17}}
    hover = request("textDocument/hover", position)
    hover_text = json.dumps(hover)
    if not hover or "greeting" not in hover_text or "string" not in hover_text:
        raise RuntimeError("hover response did not describe greeting as a string: " + hover_text)
    definition = request("textDocument/definition", position)
    if not definition or definition[0].get("uri") != uri or definition[0].get("range", {}).get("start", {}).get("line") != 0:
        raise RuntimeError("definition response did not point to greeting declaration: " + repr(definition))
    references = request("textDocument/references", {
        **position, "context":{"includeDeclaration":True},
    }) or []
    reference_lines = {location.get("range", {}).get("start", {}).get("line") for location in references
                       if location.get("uri") == uri}
    if not {0, 1}.issubset(reference_lines):
        raise RuntimeError("references response did not include declaration and use: " + repr(references))
    print("ok - pinned TypeScript server returns React completion, hover, definition, and references")
finally:
    if proc.poll() is None:
        proc.terminate()
        proc.wait(timeout=5)
PY

if node "$REPO_ROOT/tools/node_modules/typescript/bin/tsc" --project "$TMP/react-project/tsconfig.json" --pretty false >"$TMP/diagnostics.log" 2>&1; then
    printf 'not ok - pinned TypeScript reports the known React fixture diagnostic\n' >&2
    exit 1
fi
if ! grep -Fq "Type 'number' is not assignable to type 'string'." "$TMP/diagnostics.log"; then
    printf 'not ok - pinned TypeScript reports the known React fixture diagnostic\n' >&2
    cat "$TMP/diagnostics.log" >&2
    exit 1
fi
printf 'ok - pinned TypeScript reports the known React fixture diagnostic\n'

if [ "$FIXTURE_HASH" != "$(shasum -a 256 "$REPO_ROOT/tests/fixtures/react-ts/App.tsx" "$REPO_ROOT/tests/fixtures/react-ts/tsconfig.json")" ]; then
    printf 'not ok - React source fixture remains unchanged\n' >&2
    exit 1
fi
printf 'ok - React source fixture remains unchanged\n'
