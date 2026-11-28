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
mkdir -p "$FAKEBIN" "$HOME_DIR" "$TOOLS/node_modules/.bin" "$TOOLS/node_modules/typescript/lib"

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
    env HOME="$HOME_DIR" MICROBOSS_DATA="$HOME_DIR/.local/share/microboss" \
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

FAKE_NODE_VERSION=v18.20.0 run_doctor > "$TMP/unsupported.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && grep -q 'Install Node.js' "$TMP/unsupported.out" && echo 0 || echo 1)" 'unsupported Node version fails with actionable fix'

rm "$TOOLS/node_modules/typescript/lib/tsserver.js" "$TOOLS/node_modules/.bin/ngserver"
FAKE_MICRO_VERSION=2.0.10 run_doctor > "$TMP/missing.out" 2>&1
STATUS=$?
check "$([ "$STATUS" -ne 0 ] && grep -q 'Install Micro 2.0.13' "$TMP/missing.out" && grep -q 'ngserver is missing' "$TMP/missing.out" && grep -q 'tsserver.js is missing' "$TMP/missing.out" && echo 0 || echo 1)" 'missing and outdated components fail with fixes'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
