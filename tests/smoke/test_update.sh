#!/usr/bin/env bash
# Smoke test for update dispatch and local distribution validation/staging.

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

# Fail after config and package.json have been replaced, then verify rollback.
FAIL_HOME="$TMP/fail-home"
FAIL_BIN="$TMP/fail-bin"
mkdir -p "$FAIL_HOME/.config/microboss" "$FAIL_HOME/.local/share/microboss/tools" "$FAIL_HOME/.local/bin" "$FAIL_BIN"
printf 'prior config\n' > "$FAIL_HOME/.config/microboss/settings.json"
printf 'prior manifest\n' > "$FAIL_HOME/.local/share/microboss/tools/package.json"
printf 'prior lock\n' > "$FAIL_HOME/.local/share/microboss/tools/package-lock.json"
printf 'prior launcher\n' > "$FAIL_HOME/.local/bin/microboss"
for path in "$FAIL_HOME/.config/microboss/settings.json" "$FAIL_HOME/.local/share/microboss/tools/package.json" "$FAIL_HOME/.local/share/microboss/tools/package-lock.json" "$FAIL_HOME/.local/bin/microboss"; do
    cksum "$path"
done > "$TMP/rollback-before"
cat > "$FAIL_BIN/cp" <<'EOF'
#!/bin/sh
for arg do last=$arg; done
if [ "$last" = "$FAIL_HOME/.local/share/microboss/tools/package-lock.json" ] && [ ! -e "$FAIL_BIN/failed-once" ]; then
    : > "$FAIL_BIN/failed-once"
    exit 1
fi
exec /bin/cp "$@"
EOF
chmod +x "$FAIL_BIN/cp"
if PATH="$FAIL_BIN:$PATH" FAIL_HOME="$FAIL_HOME" FAIL_BIN="$FAIL_BIN" HOME="$FAIL_HOME" XDG_CONFIG_HOME="$FAIL_HOME/.config" XDG_DATA_HOME="$FAIL_HOME/.local/share" XDG_CACHE_HOME="$FAIL_HOME/.cache" "$UPDATER" "$SOURCE" > "$TMP/failure-output" 2> "$TMP/failure-error"; then
    not_ok "injected mid-update failure is reported"
else
    ok "injected mid-update failure is reported"
fi
for path in "$FAIL_HOME/.config/microboss/settings.json" "$FAIL_HOME/.local/share/microboss/tools/package.json" "$FAIL_HOME/.local/share/microboss/tools/package-lock.json" "$FAIL_HOME/.local/bin/microboss"; do
    cksum "$path"
done > "$TMP/rollback-after"
if cmp -s "$TMP/rollback-before" "$TMP/rollback-after" && grep -q 'cannot install tools/package-lock.json' "$TMP/failure-error"; then
    ok "mid-update failure restores prior managed files byte-for-byte"
else
    not_ok "mid-update failure restores prior managed files byte-for-byte"
fi

AFTER=$(cd "$INSTALL" && cksum managed-file)
if [ "$BEFORE" = "$AFTER" ]; then ok "unrelated installation files remain unchanged"; else not_ok "unrelated installation files remain unchanged"; fi
if [ "$(cat "$HOME_TEST/.config/micro/settings.json")" = 'personal micro config' ]; then ok "personal Micro config remains untouched"; else not_ok "personal Micro config remains untouched"; fi

# Exercise the public command boundary with stubs so dispatch, explicit local
# source forwarding, doctor ordering, and failure short-circuiting are visible.
COMMAND_ROOT="$TMP/command-root"
mkdir -p "$COMMAND_ROOT/bin" "$COMMAND_ROOT/scripts"
cp "$REPO_ROOT/bin/microboss" "$COMMAND_ROOT/bin/microboss"
cat > "$COMMAND_ROOT/scripts/update.sh" <<'UPDATE'
#!/bin/sh
printf 'update:%s\n' "$*" >> "$MICROBOSS_COMMAND_LOG"
exit "${UPDATE_STATUS:-0}"
UPDATE
cat > "$COMMAND_ROOT/scripts/doctor.sh" <<'DOCTOR'
#!/bin/sh
printf 'doctor\n' >> "$MICROBOSS_COMMAND_LOG"
DOCTOR
chmod +x "$COMMAND_ROOT/bin/microboss" "$COMMAND_ROOT/scripts/update.sh" "$COMMAND_ROOT/scripts/doctor.sh"
COMMAND_LOG="$TMP/command.log"
if HOME="$HOME_TEST" MICROBOSS_COMMAND_LOG="$COMMAND_LOG" "$COMMAND_ROOT/bin/microboss" update "$SOURCE" > "$TMP/command-output" 2> "$TMP/command-error"; then
    ok "update command succeeds for an explicit local source"
else
    not_ok "update command succeeds for an explicit local source"
fi
if [ "$(sed -n '1p' "$COMMAND_LOG")" = "update:$SOURCE" ] && [ "$(sed -n '2p' "$COMMAND_LOG")" = doctor ]; then
    ok "update dispatches the source then runs doctor"
else
    not_ok "update dispatches the source then runs doctor"
fi
: > "$COMMAND_LOG"
if HOME="$HOME_TEST" MICROBOSS_COMMAND_LOG="$COMMAND_LOG" UPDATE_STATUS=7 "$COMMAND_ROOT/bin/microboss" update "$SOURCE" > "$TMP/command-output" 2> "$TMP/command-error"; then
    not_ok "update failure is propagated"
else
    ok "update failure is propagated"
fi
if [ "$(cat "$COMMAND_LOG")" = "update:$SOURCE" ]; then
    ok "doctor is skipped after update failure"
else
    not_ok "doctor is skipped after update failure"
fi

if [ "$FAIL" -eq 0 ]; then
    printf '# %d checks passed\n' "$PASS"
    exit 0
fi
printf '# %d checks failed, %d passed\n' "$FAIL" "$PASS"
exit 1
