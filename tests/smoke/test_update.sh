#!/usr/bin/env bash
# Smoke test for local distribution validation and staging.

set -uo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
UPDATER="$REPO_ROOT/scripts/update.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-update-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok %d - %s\n' "$((PASS + FAIL))" "$1"; }
not_ok() { FAIL=$((FAIL + 1)); printf 'not ok %d - %s\n' "$((PASS + FAIL))" "$1"; }

SOURCE="$TMP/source"
INSTALL="$TMP/install"
mkdir -p "$SOURCE" "$INSTALL"
printf 'installed sentinel\n' > "$INSTALL/managed-file"
BEFORE=$(cd "$INSTALL" && cksum managed-file)

if "$UPDATER" "$SOURCE" > "$TMP/stage" 2> "$TMP/error"; then
    not_ok "invalid source missing required layout fails"
else
    ok "invalid source missing required layout fails"
fi
AFTER=$(cd "$INSTALL" && cksum managed-file)
if [ "$BEFORE" = "$AFTER" ]; then ok "invalid source leaves installation unchanged"; else not_ok "invalid source leaves installation unchanged"; fi

cp -R "$REPO_ROOT/bin" "$REPO_ROOT/config" "$REPO_ROOT/tools" "$SOURCE/"
sed 's/"typescript": "5.9.3"/"typescript": "5.8.0"/' "$SOURCE/tools/package.json" > "$TMP/package.json"
mv "$TMP/package.json" "$SOURCE/tools/package.json"
if "$UPDATER" "$SOURCE" > "$TMP/stage" 2> "$TMP/error"; then
    not_ok "source with changed tool pin fails"
else
    ok "source with changed tool pin fails"
fi
AFTER=$(cd "$INSTALL" && cksum managed-file)
if [ "$BEFORE" = "$AFTER" ]; then ok "tool validation failure leaves installation unchanged"; else not_ok "tool validation failure leaves installation unchanged"; fi

cp "$REPO_ROOT/tools/package.json" "$SOURCE/tools/package.json"
if STAGE=$("$UPDATER" "$SOURCE" 2> "$TMP/error"); then
    ok "valid source stages successfully"
    if [ -x "$STAGE/bin/microboss" ] && [ -f "$STAGE/config/settings.json" ] && cmp -s "$SOURCE/tools/package-lock.json" "$STAGE/tools/package-lock.json"; then
        ok "staging contains validated distribution files"
    else
        not_ok "staging contains validated distribution files"
    fi
    rm -rf "$STAGE"
else
    not_ok "valid source stages successfully"
fi
AFTER=$(cd "$INSTALL" && cksum managed-file)
if [ "$BEFORE" = "$AFTER" ]; then ok "valid staging leaves installation unchanged"; else not_ok "valid staging leaves installation unchanged"; fi

if [ "$FAIL" -eq 0 ]; then
    printf '# %d checks passed\n' "$PASS"
    exit 0
fi
printf '# %d checks failed, %d passed\n' "$FAIL" "$PASS"
exit 1
