#!/usr/bin/env bash
# Exercise doctor checks with temporary fake Micro/Node installations.
set -uo pipefail
REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
DOCTOR=$REPO_ROOT/scripts/doctor.sh
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-doctor.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
FAKEBIN=$TMP/bin
HOME_DIR=$TMP/home
TOOLS=$HOME_DIR/.local/share/microboss/tools
DATA=$HOME_DIR/.local/share/microboss
CONFIG=$HOME_DIR/.config/microboss
CACHE=$HOME_DIR/.cache/microboss
mkdir -p "$FAKEBIN" "$HOME_DIR" "$CONFIG" "$CACHE" "$TOOLS/node_modules/.bin" "$TOOLS/node_modules/typescript/lib"

cat > "$FAKEBIN/micro" <<'MICRO'
#!/bin/sh
case ${1-} in
    -version) printf 'Version: %s\n' "${FAKE_MICRO_VERSION:-2.0.13}" ;;
    -help) printf '%s\n' 'Usage: micro [options]' '  -config-dir string' ;;
    *) exit 0 ;;
esac
MICRO
cat > "$FAKEBIN/node" <<'NODE'
#!/bin/sh
printf '%s\n' "${FAKE_NODE_VERSION:-v20.19.0}"
NODE
chmod +x "$FAKEBIN/micro" "$FAKEBIN/node"
for binary in typescript-language-server ngserver vscode-json-language-server; do : > "$TOOLS/node_modules/.bin/$binary"; chmod +x "$TOOLS/node_modules/.bin/$binary"; done
: > "$TOOLS/node_modules/typescript/lib/tsserver.js"

run_doctor() {
    env HOME="$HOME_DIR" MICROBOSS_CONFIG="$CONFIG" MICROBOSS_CACHE="$CACHE" MICROBOSS_DATA="$HOME_DIR/.local/share/microboss" \
        PATH="$FAKEBIN:/usr/bin:/bin" "$@" "$DOCTOR"
}

PASS=0
FAIL=0
check() {
    if [ "$1" -eq 0 ]; then PASS=$((PASS + 1)); printf 'ok %d - %s\n' "$((PASS + FAIL))" "$2";
    else FAIL=$((FAIL + 1)); printf 'not ok %d - %s\n' "$((PASS + FAIL))" "$2"; fi
}

run_doctor > "$TMP/healthy.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -eq 0 ] && echo 0 || echo 1)" 'healthy Micro, Node and isolated toolchain pass'
grep -q 'supports -config-dir' "$TMP/healthy.out" && check 0 'config-dir support is reported' || check 1 'config-dir support is reported'
grep -q 'vendored lsp 0.6.2' "$TMP/healthy.out" && grep -q 'settings.json is valid JSON' "$TMP/healthy.out" && check 0 'pinned plugins and configuration JSON pass' || check 1 'pinned plugins and configuration JSON pass'
grep -q 'config directory is writable' "$TMP/healthy.out" && grep -q 'data directory is writable' "$TMP/healthy.out" && grep -q 'cache directory is writable' "$TMP/healthy.out" && check 0 'isolated config, data and cache paths are writable' || check 1 'isolated config, data and cache paths are writable'
grep -q 'isolated LSP log is not present' "$TMP/healthy.out" && check 0 'missing LSP log is reported without a warning' || check 1 'missing LSP log is reported without a warning'

env HOME="$HOME_DIR" MICROBOSS_CONFIG="$CONFIG" MICROBOSS_CACHE="$CACHE" MICROBOSS_DATA="$HOME_DIR/.local/share/microboss" PATH="$FAKEBIN:/usr/bin:/bin" "$REPO_ROOT/bin/microboss" doctor --json > "$TMP/healthy.json" 2>&1
STATUS=$?
check "$([ "$STATUS" -eq 0 ] && jq -e 'type == "array" and length > 0 and .[0].id != null and .[0].status != null and .[0].fix != null' "$TMP/healthy.json" >/dev/null 2>&1 && echo 0 || echo 1)" 'healthy JSON output parses and includes stable check fields'
check "$(jq -e 'any(.[]; .status == "ok" and (.message | contains("isolated LSP log is not present"))) and all(.[]; (.message | contains("LSP startup stderr")) | not)' "$TMP/healthy.json" >/dev/null 2>&1 && echo 0 || echo 1)" 'missing LSP log has no JSON warning'

mkdir -p "$DATA/logs"
printf '%s\n' 'server initialized' 'startup-error-marker: failed to start project server' > "$DATA/logs/lsp.log"
run_doctor > "$TMP/lsp-failed.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -eq 0 ] && grep -q "WARN: recent LSP startup stderr in $DATA/logs/lsp.log: startup-error-marker" "$TMP/lsp-failed.out" && echo 0 || echo 1)" 'LSP startup stderr warns in human output without failing required checks'
env HOME="$HOME_DIR" MICROBOSS_CONFIG="$CONFIG" MICROBOSS_CACHE="$CACHE" MICROBOSS_DATA="$DATA" PATH="$FAKEBIN:/usr/bin:/bin" "$REPO_ROOT/bin/microboss" doctor --json > "$TMP/lsp-failed.json" 2>&1
STATUS=$?
check "$([ "$STATUS" -eq 0 ] && jq -e 'any(.[]; .status == "warn" and (.message | contains("startup-error-marker")) and (.message | contains("/logs/lsp.log")))' "$TMP/lsp-failed.json" >/dev/null 2>&1 && echo 0 || echo 1)" 'LSP startup stderr warns in JSON output without failing required checks'
printf '\n\n' > "$DATA/logs/lsp.log"
run_doctor > "$TMP/lsp-empty.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -eq 0 ] && grep -q 'isolated LSP log is empty' "$TMP/lsp-empty.out" && ! grep -q 'WARN: recent LSP startup stderr' "$TMP/lsp-empty.out" && echo 0 || echo 1)" 'empty LSP log is healthy'
rm -rf "$DATA/logs"

FAKE_NODE_VERSION=v18.20.0 run_doctor > "$TMP/unsupported.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && grep -q 'Install Node.js' "$TMP/unsupported.out" && echo 0 || echo 1)" 'unsupported Node version fails with actionable fix'
FAKE_NODE_VERSION=v18.20.0 env HOME="$HOME_DIR" MICROBOSS_CONFIG="$CONFIG" MICROBOSS_CACHE="$CACHE" MICROBOSS_DATA="$HOME_DIR/.local/share/microboss" PATH="$FAKEBIN:/usr/bin:/bin" FAKE_NODE_VERSION=v18.20.0 "$REPO_ROOT/bin/microboss" doctor --json > "$TMP/failing.json" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && jq -e 'any(.[]; .status == "fail" and .fix != "")' "$TMP/failing.json" >/dev/null 2>&1 && echo 0 || echo 1)" 'failing JSON output parses, exposes fixes and preserves failure exit status'

rm "$TOOLS/node_modules/typescript/lib/tsserver.js" "$TOOLS/node_modules/.bin/ngserver"
FAKE_MICRO_VERSION=2.0.10 run_doctor > "$TMP/missing.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && grep -q 'Install Micro 2.0.13' "$TMP/missing.out" && grep -q 'ngserver is missing' "$TMP/missing.out" && grep -q 'tsserver.js is missing' "$TMP/missing.out" && echo 0 || echo 1)" 'missing and outdated components fail with fixes'

rm -rf "$CACHE"
env -u TERM -u COLORTERM HOME="$HOME_DIR" MICROBOSS_CONFIG="$CONFIG" MICROBOSS_CACHE="$CACHE" \
    MICROBOSS_DATA="$HOME_DIR/.local/share/microboss" PATH="$FAKEBIN:/usr/bin:/bin" "$DOCTOR" > "$TMP/warnings.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && grep -q 'cache directory is missing or not writable' "$TMP/warnings.out" && grep -q 'Create .*cache/microboss' "$TMP/warnings.out" && echo 0 || echo 1)" 'missing required path fails with actionable hint'
grep -q 'WARN: TERM is unset' "$TMP/warnings.out" && grep -q 'WARN: COLORTERM is unset' "$TMP/warnings.out" && check 0 'unset terminal color variables produce warnings' || check 1 'unset terminal color variables produce warnings'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
