# Updating microboss

`microboss update` installs a distribution from a local directory. It does not
download or discover releases. Pass the root of a newer microboss checkout or
prepared distribution:

```sh
microboss update /path/to/microboss
```

From a source checkout, the same command is available as:

```sh
./bin/microboss update /path/to/microboss
```

The source directory must contain an executable `bin/microboss`, the required
configuration files, and `tools/package.json` plus `tools/package-lock.json`.
The updater checks that the four language-server dependencies in those files
match the versions pinned by this release, and requires `jq` for that check.
It stages the distribution before installing its configuration, launcher, and
tool manifests. It does not run npm or replace the installed
`node_modules`; the currently installed tool binaries remain in
`$MICROBOSS_DATA/tools/node_modules` until separately reinstalled through the
installer.

On success, the updater prints the backup directory and the launcher runs
`microboss doctor`. A failing doctor check means the update completed but a
required runtime check needs attention; consult [troubleshooting](troubleshooting.md).

## Backups and recovery

Before replacing files, the updater saves the previous config, launcher, and
tool manifest and lockfile under:

```text
${MICROBOSS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/microboss}/backups/update-<timestamp>-<pid>/
```

The success message gives the exact directory. If an installation step fails,
the updater attempts to restore those saved items automatically and reports
the backup path if restoration is incomplete. Keep the backup until the new
setup is verified.

To recover manually from an incomplete update, stop Micro and copy back the
items that the update manages. Use the actual paths from your environment (or
the defaults below):

```sh
CONFIG=${MICROBOSS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/microboss}
DATA=${MICROBOSS_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/microboss}
BIN=${MICROBOSS_BIN:-$HOME/.local/bin}
BACKUP=/path/printed/by/microboss-update

rm -rf "$CONFIG"
[ ! -e "$BACKUP/config" ] || cp -R "$BACKUP/config" "$CONFIG"
for file in package.json package-lock.json; do
  rm -f "$DATA/tools/$file"
  [ ! -e "$BACKUP/tools/$file" ] || cp -p "$BACKUP/tools/$file" "$DATA/tools/$file"
done
rm -f "$BIN/microboss"
[ ! -e "$BACKUP/launcher" ] || cp -p "$BACKUP/launcher" "$BIN/microboss"
```

If a managed item did not exist before the update, there is no corresponding
backup entry; the commands above remove the newly installed item. After
recovery, run `microboss doctor`.

## Development installs

`microboss install --dev` makes the installed config path a symlink to the
source checkout's `config/`, so editing that checkout changes the live config.
An update replaces the config path with the distribution's config directory;
it therefore ends the live symlink arrangement. The updater saves the old
symlink in its backup directory. To resume development against a checkout,
reinstall from that checkout with `microboss install --dev` (use `--force` if
the installed config path already exists).

The launcher puts the pinned toolchain's `node_modules/.bin` first on `PATH`
when present, so global tools do not take precedence. Updating the manifest
and lockfile does not itself change those installed binaries. To refresh the
toolchain to the checkout's pins, run its installer without `--no-tools`.
