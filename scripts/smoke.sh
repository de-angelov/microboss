#!/usr/bin/env bash
# Run the repeatable user-facing smoke checks in a fixed order.

set -u

REPO_ROOT=$(CDPATH= cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TEST_DIR=${MICROBOSS_SMOKE_TEST_DIR:-$REPO_ROOT/tests/smoke}

tests=(
    test_launcher.sh
    test_settings.sh
    test_bindings.sh
    test_filemanager.sh
    test_fzf.sh
    test_funscript_syntax.sh
    test_funscript_lsp.sh
    test_ts_lsp.sh
)

for test in "${tests[@]}"; do
    command="$TEST_DIR/$test"
    printf '==> %s\n' "$test"
    if bash "$command"; then
        :
    else
        status=$?
        printf 'Smoke suite failed: bash %s\n' "$command" >&2
        exit "$status"
    fi
done

printf 'Smoke suite passed (%d checks)\n' "${#tests[@]}"
