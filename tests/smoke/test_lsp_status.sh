#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-lsp-status.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

mkdir -p "$TMP/empty" "$TMP/typescript/src" "$TMP/angular/src"
touch "$TMP/typescript/tsconfig.json" "$TMP/angular/angular.json"
printf '{"dependencies":{"@angular/core":"21.2.0"}}\n' > "$TMP/angular/package.json"

empty=$(bash "$REPO_ROOT/scripts/lsp-status.sh" --json "$TMP/empty")
ts=$(bash "$REPO_ROOT/scripts/lsp-status.sh" --json "$TMP/typescript/src")
ng=$(bash "$REPO_ROOT/scripts/lsp-status.sh" --json "$TMP/angular/src")
python3 - "$empty" "$ts" "$ng" "$TMP" <<'PY'
import json, sys
empty, ts, ng = (json.loads(value) for value in sys.argv[1:4])
base = sys.argv[4]
assert empty["selected_root"] == base + "/empty"
assert empty["server"] == "typescript-language-server --stdio"
assert ts["selected_root"] == base + "/typescript"
assert ts["server"] == "typescript-language-server --stdio"
assert ng["selected_root"] == base + "/angular"
assert ng["server"] == "ngserver"
assert ng["warning"] and "ambiguous" in ng["warning"]
print("LSP status fixtures passed")
PY
