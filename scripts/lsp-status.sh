#!/usr/bin/env bash
# Report the project roots and LSP routing for the current directory.
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(dirname "$SCRIPT_DIR")
exec python3 - "$REPO_ROOT" "$@" <<'PY'
import json
import os
import sys

repo, *args = sys.argv[1:]
json_output = False
path = os.getcwd()
path_seen = False
for arg in args:
    if arg == "--json":
        json_output = True
    elif not path_seen:
        path = os.path.abspath(arg)
        path_seen = True
    else:
        print("usage: lsp-status.sh [--json] [project-path]", file=sys.stderr)
        raise SystemExit(2)
if not os.path.isdir(path):
    path = os.path.dirname(path)

def find_root(start, markers):
    current = start
    while True:
        if os.path.basename(current) != "node_modules" and not any(
            "/node_modules/" in current + "/" for _ in [0]
        ):
            if any(os.path.isfile(os.path.join(current, marker)) for marker in markers):
                return current
        parent = os.path.dirname(current)
        if parent == current:
            return start
        current = parent

ts_root = find_root(path, ("tsconfig.json", "jsconfig.json", "package.json"))
angular_root = None
current = path
while True:
    if os.path.isfile(os.path.join(current, "angular.json")):
        angular_root = current
        break
    parent = os.path.dirname(current)
    if parent == current:
        break
    current = parent

angular = False
if angular_root:
    try:
        with open(os.path.join(angular_root, "package.json"), encoding="utf-8") as f:
            package = json.load(f)
        angular = "@angular/core" in package.get("dependencies", {}) or "@angular/core" in package.get("devDependencies", {})
    except (OSError, ValueError):
        pass

kind = "typescript"
selected_root = ts_root
server = "typescript-language-server --stdio"
warning = None
if angular:
    nested_ts = ts_root != angular_root and ts_root.startswith(angular_root + os.sep)
    if not nested_ts:
        kind = "angular"
        selected_root = angular_root
        server = "ngserver"
    warning = "Angular template ownership is ambiguous; the editor routes only recognized component templates to ngserver."

result = {"project": path, "typescript_root": ts_root,
          "angular_root": angular_root if angular else None,
          "project_root": selected_root, "selected_root": selected_root, "kind": kind,
          "server": server, "warning": warning}
if json_output:
    print(json.dumps(result, sort_keys=True))
else:
    print(f"Project: {path}\nTypeScript root: {ts_root}")
    if angular_root:
        print(f"Angular root: {angular_root if angular else 'detected, package is not Angular'}")
    print(f"Project root: {selected_root}\nServer: {server}")
    if warning:
        print(f"Warning: {warning}")
PY
