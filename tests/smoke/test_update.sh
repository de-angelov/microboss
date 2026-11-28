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
HOME_TEST="$TMP/home"
mkdir -p "$SOURCE" "$INSTALL" "$HOME_TEST/.config/micro"
printf 'installed sentinel\n' > "$INSTALL/managed-file"
printf 'personal micro config\n' > "$HOME_TEST/.config/micro/settings.json"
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
mkdir -p "$HOME_TEST/.config/microboss" "$HOME_TEST/.local/share/microboss/tools" "$HOME_TEST/.local/bin"
printf 'old managed config\n' > "$HOME_TEST/.config/microboss/settings.json"
printf 'old tool manifest\n' > "$HOME_TEST/.local/share/microboss/tools/package.json"
printf 'old launcher\n' > "$HOME_TEST/.local/bin/microboss"
if HOME="$HOME_TEST" XDG_CONFIG_HOME="$HOME_TEST/.config" XDG_DATA_HOME="$HOME_TEST/.local/share" XDG_CACHE_HOME="$HOME_TEST/.cache" "$UPDATER" "$SOURCE" > "$TMP/output" 2> "$TMP/error"; then
    ok "valid source updates the temporary installation"
    if grep -q 'backup:' "$TMP/output" && cmp -s "$SOURCE/config/settings.json" "$HOME_TEST/.config/microboss/settings.json" && cmp -s "$SOURCE/tools/package-lock.json" "$HOME_TEST/.local/share/microboss/tools/package-lock.json" && cmp -s "$SOURCE/bin/microboss" "$HOME_TEST/.local/bin/microboss"; then
        ok "managed files replaced and prior files backed up"
    else
        not_ok "managed files replaced and prior files backed up"
    fi
    BACKUP=$(sed -n 's/^updated; backup: //p' "$TMP/output")
    if [ -f "$BACKUP/config/settings.json" ] && [ "$(cat "$BACKUP/config/settings.json")" = 'old managed config' ] && [ "$(cat "$BACKUP/tools/package.json")" = 'old tool manifest' ] && [ "$(cat "$BACKUP/launcher")" = 'old launcher' ]; then
        ok "backup contains original managed files"
    else
        not_ok "backup contains original managed files"
    fi
else
    not_ok "valid source updates the temporary installation"
fi
AFTER=$(cd "$INSTALL" && cksum managed-file)
if [ "$BEFORE" = "$AFTER" ]; then ok "unrelated installation files remain unchanged"; else not_ok "unrelated installation files remain unchanged"; fi
if [ "$(cat "$HOME_TEST/.config/micro/settings.json")" = 'personal micro config' ]; then ok "personal Micro config remains untouched"; else not_ok "personal Micro config remains untouched"; fi

if [ "$FAIL" -eq 0 ]; then
    printf '# %d checks passed\n' "$PASS"
    exit 0
fi
printf '# %d checks failed, %d passed\n' "$FAIL" "$PASS"
exit 1
