#!/bin/sh
# Validate, stage, and install a local microboss distribution.

set -u

die() {
    _message=$1
    if [ "${ACTIVE:-0}" -eq 1 ]; then
        rollback
    fi
    printf 'microboss-update: %s\n' "$_message" >&2
    exit 1
}

if [ "$#" -ne 1 ]; then
    printf 'Usage: update.sh DISTRIBUTION_DIR\n' >&2
    exit 2
fi

SOURCE=$1
[ -d "$SOURCE" ] || die "distribution directory not found: $SOURCE"
SOURCE=$(CDPATH= cd -P "$SOURCE" 2>/dev/null && pwd) ||
    die "cannot resolve distribution directory: $1"

for _path in bin/microboss config/settings.json config/bindings.json config/init.lua \
    tools/package.json tools/package-lock.json; do
    [ -f "$SOURCE/$_path" ] || die "distribution is incomplete: missing $_path"
done
[ -x "$SOURCE/bin/microboss" ] || die "launcher is not executable: bin/microboss"

command -v jq >/dev/null 2>&1 || die "jq is required to validate pinned tools"
_manifest=$SOURCE/tools/package.json
_lock=$SOURCE/tools/package-lock.json
for _tool_version in \
    '@angular/language-server 21.2.25' \
    'typescript 5.9.3' \
    'typescript-language-server 5.3.0' \
    'vscode-langservers-extracted 4.10.0'; do
    _name=${_tool_version% *}
    _version=${_tool_version##* }
    jq -e --arg name "$_name" --arg version "$_version" \
        '.dependencies[$name] == $version' "$_manifest" >/dev/null ||
        die "unexpected or missing pinned tool in package.json: $_name@$_version"
    jq -e --arg name "$_name" --arg version "$_version" \
        '.packages[""].dependencies[$name] == $version and .packages[("node_modules/" + $name)].version == $version' \
        "$_lock" >/dev/null ||
        die "unexpected or missing pinned tool in package-lock.json: $_name@$_version"
done

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/microboss-update.XXXXXX") ||
    die "cannot create staging directory"
if ! cp -R "$SOURCE/bin" "$SOURCE/config" "$SOURCE/tools" "$STAGE/"; then
    rm -rf "$STAGE"
    die "cannot stage distribution"
fi

if [ -z "${HOME:-}" ]; then
    rm -rf "$STAGE"
    die "HOME is not set"
fi
CONFIG_DIR=${MICROBOSS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/microboss}
DATA_DIR=${MICROBOSS_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/microboss}
CACHE_DIR=${MICROBOSS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/microboss}
BIN_DIR=${MICROBOSS_BIN:-${HOME}/.local/bin}
BACKUP_DIR=$CACHE_DIR/backups/update-$(date +%Y%m%d%H%M%S 2>/dev/null || printf run)-$$
mkdir -p "$BACKUP_DIR" "$(dirname "$CONFIG_DIR")" "$DATA_DIR/tools" "$BIN_DIR" || {
    rm -rf "$STAGE"
    die "cannot create install directories"
}

backup() {
    _backup_src=$1 _backup_dest=$2
    [ -e "$_backup_src" ] || [ -L "$_backup_src" ] || return 0
    mkdir -p "$(dirname "$_backup_dest")" || die "cannot create backup directory"
    if [ -L "$_backup_src" ]; then
        ln -s "$(readlink "$_backup_src")" "$_backup_dest" || die "cannot back up $_backup_src"
    elif [ -d "$_backup_src" ]; then
        cp -R "$_backup_src" "$_backup_dest" || die "cannot back up $_backup_src"
    else
        cp -p "$_backup_src" "$_backup_dest" || die "cannot back up $_backup_src"
    fi
}

restore() {
    _restore_src=$1 _restore_dest=$2
    rm -rf "$_restore_dest" || return 1
    if [ -e "$_restore_src" ] || [ -L "$_restore_src" ]; then
        mkdir -p "$(dirname "$_restore_dest")" || return 1
        cp -R "$_restore_src" "$_restore_dest" || return 1
    fi
}
ACTIVE=0
rollback() {
    [ "$ACTIVE" -eq 1 ] || return 0
    _rollback_failed=0
    restore "$BACKUP_DIR/config" "$CONFIG_DIR" || _rollback_failed=1
    restore "$BACKUP_DIR/tools/package.json" "$DATA_DIR/tools/package.json" || _rollback_failed=1
    restore "$BACKUP_DIR/tools/package-lock.json" "$DATA_DIR/tools/package-lock.json" || _rollback_failed=1
    restore "$BACKUP_DIR/launcher" "$BIN_DIR/microboss" || _rollback_failed=1
    ACTIVE=0
    if [ "$_rollback_failed" -ne 0 ]; then
        printf 'microboss-update: rollback was incomplete; recover originals from %s\n' "$BACKUP_DIR" >&2
    fi
}
replace_dir() {
    _replace_src=$1 _replace_dest=$2
    _replace_new=${_replace_dest}.microboss-update-$$
    rm -rf "$_replace_new"
    cp -R "$_replace_src" "$_replace_new" || die "cannot stage $_replace_dest"
    rm -rf "$_replace_dest" && mv "$_replace_new" "$_replace_dest" || die "cannot replace $_replace_dest"
}

backup "$CONFIG_DIR" "$BACKUP_DIR/config"
backup "$DATA_DIR/tools/package.json" "$BACKUP_DIR/tools/package.json"
backup "$DATA_DIR/tools/package-lock.json" "$BACKUP_DIR/tools/package-lock.json"
backup "$BIN_DIR/microboss" "$BACKUP_DIR/launcher"
ACTIVE=1
replace_dir "$STAGE/config" "$CONFIG_DIR"
for _file in package.json package-lock.json; do
    cp -p "$STAGE/tools/$_file" "$DATA_DIR/tools/$_file" || die "cannot install tools/$_file"
done
cp -p "$STAGE/bin/microboss" "$BIN_DIR/microboss" || die "cannot install launcher"
ACTIVE=0
rm -rf "$STAGE"
printf 'updated; backup: %s\n' "$BACKUP_DIR"
