#!/bin/sh
# Check Micro and the isolated microboss language-server toolchain.
set -u

PROGRAM=microboss
MICRO_MIN_VERSION=2.0.13
NODE_RANGE='^20.19.0 || ^22.12.0 || >=24.0.0'
failures=0
json=${MICROBOSS_DOCTOR_JSON:-0}
first=1
check_number=0
json_escape() { sed 's/\\/\\\\/g; s/"/\\"/g'; }
emit() {
    status=$1; message=$2; fix=$3
    check_number=$((check_number + 1))
    id=$(printf 'doctor-%02d' "$check_number")
    if [ "$json" = 1 ]; then
        [ "$first" -eq 1 ] || printf ',\n'
        first=0
        printf '{"id":"%s","status":"%s","message":"%s","fix":"%s"}' \
            "$(printf '%s' "$id" | json_escape)" "$status" \
            "$(printf '%s' "$message" | json_escape)" "$(printf '%s' "$fix" | json_escape)"
    elif [ "$status" = ok ]; then printf 'ok: %s\n' "$message"
    elif [ "$status" = fail ]; then printf 'FAIL: %s\n  Fix: %s\n' "$message" "$fix"
    else printf 'WARN: %s\n  Hint: %s\n' "$message" "$fix"; fi
}
check_ok() { emit ok "$1" ''; }
check_fail() { emit fail "$1" "$2"; failures=$((failures + 1)); }
check_warn() { emit warn "$1" "$2"; }

if [ "${1-}" = --json ]; then json=1; shift; fi
if [ "$#" -ne 0 ]; then printf '%s\n' 'Usage: microboss doctor [--json]' >&2; exit 2; fi
[ "$json" = 1 ] && printf '[\n'

resolve_script_dir() {
    _script=$1
    case $_script in */*) ;; *) _script=$(command -v "$_script" 2>/dev/null) || return 1 ;; esac
    while [ -L "$_script" ]; do
        _dir=$(CDPATH= cd -P "$(dirname "$_script")" 2>/dev/null && pwd) || return 1
        _target=$(readlink "$_script") || return 1
        case $_target in /*) _script=$_target ;; *) _script=$_dir/$_target ;; esac
    done
    CDPATH= cd -P "$(dirname "$_script")" && pwd
}

SCRIPT_DIR=$(resolve_script_dir "$0") || { printf '%s: cannot locate doctor script\n' "$PROGRAM" >&2; exit 1; }
ROOT=$(dirname "$SCRIPT_DIR")
DATA_DIR=${MICROBOSS_DATA:-${XDG_DATA_HOME:-${HOME:-}/.local/share}/microboss}
CONFIG_DIR=${MICROBOSS_CONFIG:-${XDG_CONFIG_HOME:-${HOME:-}/.config}/microboss}
CACHE_DIR=${MICROBOSS_CACHE:-${XDG_CACHE_HOME:-${HOME:-}/.cache}/microboss}
TOOLS_DIR=$DATA_DIR/tools

if ! command -v micro >/dev/null 2>&1; then
    check_fail 'Micro is missing from PATH' "Install Micro $MICRO_MIN_VERSION or newer and ensure micro is on PATH."
else
    micro_version=$(micro -version 2>&1 || true)
    micro_num=$(printf '%s\n' "$micro_version" | sed -n 's/.*\([0-9][0-9]*\)\.\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1.\2.\3/p' | head -n 1)
    if [ -z "$micro_num" ] || [ "$(printf '%s\n%s\n' "$MICRO_MIN_VERSION" "$micro_num" | sort -V | head -n 1)" != "$MICRO_MIN_VERSION" ]; then
        check_fail "Micro version is too old or unrecognized (${micro_version:-unknown})" "Install Micro $MICRO_MIN_VERSION or newer."
    else
        check_ok "Micro $micro_num"
    fi
    micro_help=$(micro -help 2>&1 || true)
    case $micro_help in *-config-dir*) check_ok 'Micro supports -config-dir' ;; *) check_fail 'Micro does not advertise -config-dir support' "Install Micro $MICRO_MIN_VERSION or newer, which supports -config-dir." ;; esac
fi

for plugin_version in 'lsp 0.6.2' 'filemanager 3.5.1' 'fzf 1.1.1'; do
    plugin=${plugin_version% *}
    expected=${plugin_version##* }
    version_file=$ROOT/config/plug/$plugin/VERSION
    if [ "$plugin" = lsp ]; then
        actual=$(sed -n '1s/.*"\([^"]*\)".*/\1/p' "$ROOT/config/plug/lsp/main.lua")
    else
        actual=$(cat "$version_file" 2>/dev/null || true)
    fi
    if [ "$actual" = "$expected" ]; then
        check_ok "vendored $plugin $actual"
    else
        check_fail "vendored $plugin version is ${actual:-missing} (expected $expected)" "Restore config/plug/$plugin from the distribution pinned at $expected."
    fi
done

if command -v jq >/dev/null 2>&1; then
    for config_file in settings.json bindings.json; do
        if jq empty "$ROOT/config/$config_file" >/dev/null 2>&1; then
            check_ok "config/$config_file is valid JSON"
        else
            check_fail "config/$config_file is missing or invalid JSON" "Restore or correct $ROOT/config/$config_file so it contains valid JSON."
        fi
    done
else
    check_fail 'jq is missing; cannot validate configuration JSON' 'Install jq and rerun microboss doctor.'
fi

for directory in "config:$CONFIG_DIR" "data:$DATA_DIR" "cache:$CACHE_DIR"; do
    label=${directory%%:*}
    path=${directory#*:}
    if [ -d "$path" ] && [ -w "$path" ]; then
        check_ok "$label directory is writable ($path)"
    else
        check_fail "$label directory is missing or not writable ($path)" "Create $path and grant the current user write access."
    fi
done

if [ -n "${TERM:-}" ]; then check_ok "TERM is set ($TERM)"; else check_warn 'TERM is unset' 'Set TERM to your terminal type (for example xterm-256color) for reliable color and key handling.'; fi
if [ -n "${COLORTERM:-}" ]; then check_ok "COLORTERM is set ($COLORTERM)"; else check_warn 'COLORTERM is unset' 'Set COLORTERM=truecolor if your terminal supports 24-bit color.'; fi
for optional_binary in fzf rg; do
    if command -v "$optional_binary" >/dev/null 2>&1; then check_ok "$optional_binary is available"; else check_warn "$optional_binary is missing from PATH" "Install $optional_binary to enable the associated optional workflow."; fi
done

if ! command -v node >/dev/null 2>&1; then
    check_fail 'Node.js is missing from PATH' "Install Node.js $NODE_RANGE."
else
    node_version=$(node --version 2>/dev/null || true)
    version=${node_version#v}; major=${version%%.*}; rest=${version#*.}; minor=${rest%%.*}
    supported=0
    case $major:$minor in
        *[!0-9:]*|:*) ;;
        *)
            if { [ "$major" -eq 20 ] && [ "$minor" -ge 19 ]; } ||
                { [ "$major" -eq 22 ] && [ "$minor" -ge 12 ]; } || [ "$major" -ge 24 ]; then supported=1; fi
            ;;
    esac
    if [ "$supported" -eq 1 ]; then check_ok "Node.js $node_version (supported)"; else check_fail "Node.js version is unsupported (${node_version:-unknown})" "Install Node.js $NODE_RANGE."; fi
fi

for binary in typescript-language-server ngserver vscode-json-language-server; do
    if [ -x "$TOOLS_DIR/node_modules/.bin/$binary" ]; then check_ok "isolated $binary is installed"; else check_fail "isolated $binary is missing" "Run microboss install to install the pinned toolchain under $TOOLS_DIR."; fi
done
if [ -f "$TOOLS_DIR/node_modules/typescript/lib/tsserver.js" ]; then
    check_ok 'isolated TypeScript tsserver.js is installed'
else
    check_fail 'isolated TypeScript tsserver.js is missing' "Run microboss install to install the pinned toolchain under $TOOLS_DIR."
fi

LSP_LOG=$DATA_DIR/logs/lsp.log
if [ -f "$LSP_LOG" ]; then
    lsp_error=$(awk 'NF { line = $0 } END { print line }' "$LSP_LOG")
    if [ -n "$lsp_error" ]; then
        check_warn "recent LSP startup stderr in $LSP_LOG: $lsp_error" "Review the isolated LSP log at $LSP_LOG."
    else
        check_ok "isolated LSP log is empty ($LSP_LOG)"
    fi
else
    check_ok "isolated LSP log is not present ($LSP_LOG)"
fi

[ "$json" = 1 ] && printf '\n]\n'
[ "$failures" -eq 0 ] || exit 1
if [ "$json" = 0 ]; then printf 'Doctor checks passed.\n'; fi
