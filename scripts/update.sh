#!/bin/sh
# Validate and stage a local microboss distribution without touching an install.

set -u

die() {
    printf 'microboss-update: %s\n' "$1" >&2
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
printf '%s\n' "$STAGE"
