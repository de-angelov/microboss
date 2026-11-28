#!/usr/bin/env bash
# Verify the suite runs checks in order and stops at the first failure.

set -euo pipefail

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/microboss-smoke.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

make_fakes() {
    local dir=$1
    mkdir -p "$dir"
    local name
    for name in test_launcher test_settings test_bindings test_filemanager test_fzf \
        test_funscript_syntax test_funscript_lsp test_ts_lsp; do
        cat > "$dir/$name.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$(basename "$0" .sh)" >> "$SMOKE_ORDER"
EOF
        chmod +x "$dir/$name.sh"
    done
}

FAKES="$TMP/pass"
make_fakes "$FAKES"
export SMOKE_ORDER="$TMP/order"
export MICROBOSS_SMOKE_TEST_DIR="$FAKES"

if ! bash "$REPO_ROOT/scripts/smoke.sh" >"$TMP/pass.out" 2>&1; then
    cat "$TMP/pass.out" >&2
    printf 'smoke runner failed with successful checks\n' >&2
    exit 1
fi
expected=$'test_launcher\ntest_settings\ntest_bindings\ntest_filemanager\ntest_fzf\ntest_funscript_syntax\ntest_funscript_lsp\ntest_ts_lsp'
if [ "$(cat "$SMOKE_ORDER")" != "$expected" ]; then
    printf 'checks ran in the wrong order\n' >&2
    cat "$SMOKE_ORDER" >&2
    exit 1
fi

FAIL_DIR="$TMP/fail"
make_fakes "$FAIL_DIR"
cat > "$FAIL_DIR/test_bindings.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$(basename "$0" .sh)" >> "$SMOKE_ORDER"
exit 23
EOF
export MICROBOSS_SMOKE_TEST_DIR="$FAIL_DIR"
: > "$SMOKE_ORDER"
if bash "$REPO_ROOT/scripts/smoke.sh" >"$TMP/fail.out" 2>&1; then
    printf 'smoke runner succeeded after a check failed\n' >&2
    exit 1
fi
if [ "$(cat "$SMOKE_ORDER")" != $'test_launcher\ntest_settings\ntest_bindings' ]; then
    printf 'runner did not stop at the failing check\n' >&2
    cat "$SMOKE_ORDER" >&2
    exit 1
fi
if ! grep -Fq "Smoke suite failed: bash $FAIL_DIR/test_bindings.sh" "$TMP/fail.out"; then
    printf 'runner did not report the failing command\n' >&2
    cat "$TMP/fail.out" >&2
    exit 1
fi

printf 'Smoke runner ordering and failure propagation passed\n'
