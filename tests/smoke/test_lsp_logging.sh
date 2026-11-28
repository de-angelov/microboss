#!/usr/bin/env bash
# Verify stderr logging is isolated to the data directory and rotates at 1 MiB.
set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
for tool in micro tmux python3; do
    command -v "$tool" >/dev/null 2>&1 || { printf 'missing required test tool: %s\n' "$tool" >&2; exit 1; }
done
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-logging.XXXXXX") || exit 1
SOCKET="mb-logging-$$" SESSION="mb-logging-$$"
cleanup() { tmux -L "$SOCKET" kill-server >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT HUP INT TERM
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
DATA="$XDG_DATA_HOME/microboss"
mkdir -p "$HOME" "$TMP/project" "$DATA/logs"
cp -a "$REPO_ROOT/config" "$TMP/config"
touch "$TMP/project/file.ts"
python3 - "$TMP/config/settings.json" "$TMP/fake-lsp" "$DATA/logs/lsp.log" <<'PY'
import json, os, sys
settings, server, logfile = sys.argv[1:]
with open(settings) as f: data = json.load(f)
data['lsp.server'] = f'typescript={server}'
with open(settings, 'w') as f: json.dump(data, f)
with open(logfile, 'w') as f: f.write('x' * 1048576)
PY
cat > "$TMP/fake-lsp" <<'PY'
#!/usr/bin/env python3
import json, sys
print('startup-error-marker', file=sys.stderr, flush=True)
while True:
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line: raise SystemExit
        if line in (b'\r\n', b'\n'): break
        k, v = line.decode().split(':', 1); headers[k.lower()] = v.strip()
    message = json.loads(sys.stdin.buffer.read(int(headers['content-length'])))
    if message.get('method') == 'initialize':
        body = json.dumps({'jsonrpc':'2.0','id':message['id'],'result':{'capabilities':{}}}).encode()
        sys.stdout.buffer.write(b'Content-Length: '+str(len(body)).encode()+b'\r\n\r\n'+body); sys.stdout.buffer.flush()
PY
chmod +x "$TMP/fake-lsp"
MICRO_BIN=$(command -v micro)
tmux -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
    "MICROBOSS_DATA='$DATA' '$MICRO_BIN' -config-dir '$TMP/config' '$TMP/project/file.ts'"
found=0
for _ in $(seq 1 80); do
    [ -f "$DATA/logs/lsp.log" ] && grep -q startup-error-marker "$DATA/logs/lsp.log" && { found=1; break; }
    tmux -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || break
    sleep 0.1
done
if [ "$found" -eq 1 ] && [ "$(wc -c < "$DATA/logs/lsp.log.1")" -eq 1048576 ] && [ "$(cat "$DATA/logs/lsp.log.1")" != old ]; then
    printf 'ok - startup stderr is logged under MICROBOSS_DATA and prior 1 MiB log is retained\n'
else
    printf 'not ok - startup stderr log location or rotation failed\n' >&2
    tmux -L "$SOCKET" capture-pane -p -t "$SESSION" >&2 2>/dev/null || true
    cat "$HOME/.cache/micro/log.txt" >&2 2>/dev/null || true
    exit 1
fi
# FunScript launch behavior remains covered by the existing focused launcher test.
bash "$REPO_ROOT/tests/smoke/test_funscript_lsp_launcher.sh"
