#!/usr/bin/env bash
# Exercise the standalone LSP root helper inside Micro's embedded Lua runtime.
set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-root.XXXXXX") || exit 1
SOCKET="mb-root-$$"
SESSION="mb-root-$$"
MICRO_BIN=$(command -v micro) || { echo 'micro is required' >&2; exit 1; }
TMUX_BIN=$(command -v tmux) || { echo 'tmux is required' >&2; exit 1; }
LOG="$TMP/log.txt"
OUT="$TMP/micro.out"
cleanup() {
    "$TMUX_BIN" -L "$SOCKET" kill-server >/dev/null 2>&1 || true
    rm -rf "$TMP"
}
trap cleanup EXIT HUP INT TERM

export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config"
export XDG_CACHE_HOME="$TMP/home/.cache" XDG_DATA_HOME="$TMP/home/.local/share"
mkdir -p "$HOME" "$TMP/config/plug/rootprobe" \
    "$TMP/fixture/outer/nested/src" "$TMP/fixture/missing/a/b" \
    "$TMP/fixture/workspace/app/src" \
    "$TMP/fixture/dependencies/node_modules/package/src"
cp "$REPO_ROOT/config/plug/lsp/root.lua" "$TMP/config/plug/rootprobe/root.lua"
touch "$TMP/fixture/outer/package.json" "$TMP/fixture/outer/nested/tsconfig.json"
touch "$TMP/fixture/outer/angular.json" "$TMP/fixture/workspace/angular.json"
touch "$TMP/fixture/workspace/app/tsconfig.json"
touch "$TMP/fixture/dependencies/package.json"
touch "$TMP/fixture/dependencies/node_modules/package/package.json"
cat > "$TMP/config/plug/rootprobe/main.lua" <<'LUA'
local micro = import("micro")
local root = dofile(os.getenv("ROOT_HELPER"))
function init()
    local base = os.getenv("ROOT_FIXTURE")
    local cases = {
        {"nested", root.find(base .. "/outer/nested/src/file.ts"), base .. "/outer/nested"},
        {"missing", root.find(base .. "/missing/a/b/file.ts"), base .. "/missing/a/b"},
        {"node_modules", root.find(base .. "/dependencies/node_modules/package/src/file.ts"), base .. "/dependencies"},
        {"angular_independent_ts", root.find(base .. "/workspace/app/src/file.ts"), base .. "/workspace/app"},
    }
    for _, case in ipairs(cases) do
        if case[2] == case[3] then micro.Log("ROOTTEST PASS " .. case[1])
        else micro.Log("ROOTTEST FAIL " .. case[1] .. " got=" .. tostring(case[2])) end
    end
    local angularCases = {
        {"angular_outer", root.findAngular(base .. "/outer/nested/src/file.ts"), base .. "/outer"},
        {"angular_nearest", root.findAngular(base .. "/workspace/app/src/file.ts"), base .. "/workspace"},
        {"angular_missing", root.findAngular(base .. "/missing/a/b/file.ts"), nil},
    }
    for _, case in ipairs(angularCases) do
        if case[2] == case[3] then micro.Log("ROOTTEST PASS " .. case[1])
        else micro.Log("ROOTTEST FAIL " .. case[1] .. " got=" .. tostring(case[2])) end
    end
end
LUA
export ROOT_HELPER="$TMP/config/plug/rootprobe/root.lua" ROOT_FIXTURE="$TMP/fixture"

"$TMUX_BIN" -L "$SOCKET" new-session -d -s "$SESSION" -x 100 -y 30 \
    "cd '$TMP' && '$MICRO_BIN' -config-dir '$TMP/config' -debug '$TMP/fixture/missing/a/b/file.ts' >'$OUT' 2>&1"
for _ in $(seq 1 60); do
    grep -q 'ROOTTEST ' "$LOG" 2>/dev/null && break
    "$TMUX_BIN" -L "$SOCKET" has-session -t "$SESSION" >/dev/null 2>&1 || break
    sleep 0.1
done
if [ "$(grep -c 'ROOTTEST PASS' "$LOG" 2>/dev/null || true)" = 7 ]; then
    echo 'root detection fixtures passed'
    exit 0
fi
grep 'ROOTTEST ' "$LOG" 2>/dev/null || tail -n 8 "$OUT" 2>/dev/null
exit 1
