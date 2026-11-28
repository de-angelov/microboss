#!/usr/bin/env bash
# Verify Angular TypeScript and explicitly associated templates select ngserver.
set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-angular-lsp.XXXXXX") || exit 1
SOCKET="mb-anglsp-$$"
SESSION="mb-anglsp-$$"
cleanup() { tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
mkdir -p "$HOME" "$TMP/project/src" "$TMP/project/libs/shared/src" "$TMP/fakebin" "$TMP/tools/node_modules/typescript/lib" "$TMP/tools/node_modules/@angular/language-server/bin"
cp -a "$REPO_ROOT/config" "$TMP/config"
touch "$TMP/project/angular.json" "$TMP/project/src/app.ts" "$TMP/project/src/app.component.html" "$TMP/project/src/ordinary.html" "$TMP/project/libs/shared/tsconfig.json" "$TMP/project/libs/shared/src/lib.ts"
printf "@Component({templateUrl: './app.component.html'})\nexport class App {}\n" > "$TMP/project/src/app.component.ts"
printf '{"dependencies":{"@angular/core":"21.2.0"}}\n' > "$TMP/project/package.json"

cat > "$TMP/fake-server" <<'PY'
#!/usr/bin/env python3
import json, os, sys
while True:
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line: raise SystemExit
        if line in (b"\r\n", b"\n"): break
        key, value = line.decode().split(":", 1)
        headers[key.lower()] = value.strip()
    message = json.loads(sys.stdin.buffer.read(int(headers["content-length"])))
    if message.get("method") == "initialize":
        with open(os.environ["ANGULAR_LSP_LOG"], "a") as stream:
            stream.write(json.dumps({"command": os.path.basename(sys.argv[0]), "argv": sys.argv[1:], "root": message["params"]["rootUri"]}) + "\n")
        body = json.dumps({"jsonrpc":"2.0", "id":message["id"], "result":{"capabilities":{}}}).encode()
        sys.stdout.buffer.write(b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
        sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-server"
ln -s "$TMP/fake-server" "$TMP/fakebin/ngserver"
ln -s "$TMP/fake-server" "$TMP/fakebin/typescript-language-server"
MICRO_BIN=$(command -v micro)
export PATH="$TMP/fakebin:$PATH" MICROBOSS_DATA="$TMP" ANGULAR_LSP_LOG="$TMP/starts.jsonl" MICRO_LSP="html=typescript-language-server --stdio,typescript=typescript-language-server --stdio"
run_case() {
    local relative=$1 expected=$2 root=$3
    : > "$ANGULAR_LSP_LOG"
    tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
        "cd '$TMP/project' && '$MICRO_BIN' -config-dir '$TMP/config' '$TMP/project/$relative'"
    for _ in $(seq 1 80); do
        [ -s "$ANGULAR_LSP_LOG" ] && break
        tmux -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || break
        sleep 0.1
    done
    if [ ! -s "$ANGULAR_LSP_LOG" ]; then
        printf 'not ok - server starts for %s\n' "$relative" >&2
        tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
        return 1
    fi
    python3 - "$ANGULAR_LSP_LOG" "$expected" "$root" "$TMP/tools/node_modules" <<'PY'
import json, sys
path, executable, root, modules = sys.argv[1:]
rows = [json.loads(line) for line in open(path)]
if len(rows) != 1: raise SystemExit("expected exactly one server, got " + str(len(rows)))
row = rows[0]
if row["command"] != executable: raise SystemExit("wrong server: " + repr(row))
if row["root"] != root: raise SystemExit("wrong root: " + row["root"])
if executable == "ngserver":
    expected = ["--stdio", "--tsProbeLocations", modules + "/typescript/lib", "--ngProbeLocations", modules + "/@angular/language-server/bin"]
    if row["argv"] != expected: raise SystemExit("wrong ngserver probes: " + repr(row["argv"]))
elif row["argv"] != ["--stdio"]: raise SystemExit("wrong TypeScript arguments: " + repr(row["argv"]))
PY
    local status=$?
    if [ "$status" -eq 0 ]; then printf 'ok - %s routes to %s at %s\n' "$relative" "$expected" "$root"; fi
    tmux -L "$SOCKET" kill-session -t "$SESSION" >/dev/null 2>&1 || true
    return "$status"
}

run_case src/app.ts ngserver "file://$TMP/project" || exit 1
run_case src/app.component.html ngserver "file://$TMP/project" || exit 1
run_case src/ordinary.html typescript-language-server "file://$TMP/project" || exit 1
run_case libs/shared/src/lib.ts typescript-language-server "file://$TMP/project/libs/shared" || exit 1
printf '{"dependencies":{}}\n' > "$TMP/project/package.json"
run_case src/app.ts typescript-language-server "file://$TMP/project" || exit 1

# Exercise the pinned Angular server against a copied, real Angular workspace.
REAL="$TMP/angular-fixture"
mkdir -p "$REAL"
cp -a "$REPO_ROOT/tests/fixtures/angular/." "$REAL/"
timeout 10m npm ci --prefix "$REAL" --ignore-scripts --no-audit --no-fund >/dev/null
export ANGULAR_TOOLS="$REPO_ROOT/tools/node_modules" ANGULAR_FIXTURE="$REAL"
python3 - <<'PY'
import json, os, select, subprocess, time
root = os.environ['ANGULAR_FIXTURE']
tools = os.environ['ANGULAR_TOOLS']
server = os.path.join(tools, '@angular/language-server/bin/ngserver')
args = [server, '--stdio', '--tsProbeLocations', os.path.join(tools, 'typescript/lib'),
        '--ngProbeLocations', os.path.join(tools, '@angular/language-server/bin')]
proc = subprocess.Popen(args, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
seq = 0
def send(method, params, request=False):
    global seq
    msg = {'jsonrpc':'2.0', 'method':method, 'params':params}
    if request:
        seq += 1; msg['id'] = seq
    body = json.dumps(msg).encode()
    proc.stdin.write(b'Content-Length: %d\r\n\r\n' % len(body) + body); proc.stdin.flush()
    return seq if request else None
def receive(deadline=15):
    ready, _, _ = select.select([proc.stdout], [], [], deadline)
    if not ready: raise AssertionError('timed out waiting for Angular language server')
    headers = {}
    while True:
        line = proc.stdout.readline()
        if line in (b'\r\n', b'\n'): break
        key, value = line.decode().split(':', 1); headers[key.lower()] = value.strip()
    return json.loads(proc.stdout.read(int(headers['content-length'])))
def response(request_id):
    end = time.time() + 15
    while time.time() < end:
        msg = receive(end-time.time())
        if msg.get('id') == request_id: return msg
    raise AssertionError('missing response ' + str(request_id))
try:
    uri = 'file://' + os.path.join(root, 'src/app.component.html')
    tsuri = 'file://' + os.path.join(root, 'src/app.component.ts')
    send('initialize', {'processId':None, 'rootUri':'file://' + root, 'capabilities':{'textDocument':{'completion':{'completionItem':{'snippetSupport':False}}}}}, True)
    init = receive()
    if init.get('error'): raise AssertionError(init['error'])
    send('initialized', {})
    text = open(os.path.join(root, 'src/app.component.html')).read()
    send('textDocument/didOpen', {'textDocument':{'uri':uri,'languageId':'html','version':1,'text':text}})
    diagnostics = None
    until = time.time()+30
    while time.time()<until:
        msg=receive(until-time.time())
        if msg.get('method') == 'textDocument/publishDiagnostics' and msg.get('params',{}).get('uri') == uri:
            diagnostics=msg['params']['diagnostics']; break
    if diagnostics is None: raise AssertionError('no template diagnostics published')
    if not any('missingProperty' in d.get('message','') for d in diagnostics):
        raise AssertionError('expected missingProperty diagnostic, got ' + repr(diagnostics))
    print('ok - Angular template diagnostic')
    # Completion after the prefix `greet` in the real template.
    position = {'line':2,'character':10}
    rid=send('textDocument/completion', {'textDocument':{'uri':uri},'position':position}, True)
    result=response(rid).get('result') or {}
    items=result.get('items',[]) if isinstance(result,dict) else result
    if not any(i.get('label') == 'greeting' for i in items):
        raise AssertionError('expected greeting completion, got ' + repr(items[:20]))
    print('ok - Angular template completion')
    rid=send('textDocument/definition', {'textDocument':{'uri':uri},'position':{'line':0,'character':10}}, True)
    result=response(rid).get('result')
    locations=result if isinstance(result,list) else ([result] if result else [])
    if not any(x.get('uri') == tsuri for x in locations):
        raise AssertionError('expected title definition in component TypeScript, got ' + repr(result))
    print('ok - Angular template definition navigation')
finally:
    proc.kill(); proc.wait(timeout=5)
PY
