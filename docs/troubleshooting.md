# Troubleshooting

## Run the diagnostic

From an installed setup, run:

```sh
microboss doctor
```

To use the diagnostic from a source checkout, run `./bin/microboss doctor` from
the repository root. The optional `--json` flag prints the checks as JSON:

```sh
microboss doctor --json
```

The command exits nonzero when a required check fails. Each failure includes a
suggested fix. `TERM`, `COLORTERM`, `fzf`, and `rg` checks are warnings; they do
not fail the diagnostic.

## Common fixes

- **Micro is missing, too old, or lacks `-config-dir`:** install Micro 2.0.13
  or newer and ensure `micro` is available on `PATH`. The launcher uses
  `-config-dir` to keep its settings separate.
- **Node.js is missing or unsupported:** install Node.js
  `^20.19.0 || ^22.12.0 || >=24.0.0`, then rerun the diagnostic. Node.js is
  needed for the pinned language-server toolchain.
- **Pinned language-server tools are missing:** run `microboss install` (or
  `./bin/microboss install` from a source checkout) to
  install the isolated toolchain under
  `${MICROBOSS_DATA:-${XDG_DATA_HOME:-$HOME/.local/share}/microboss}/tools`.
  If Node.js or npm is unavailable, install those prerequisites first. If you
  used `microboss install --no-tools`, rerun `microboss install` without that
  option to install the tools.
- **`jq` is missing:** install `jq` and rerun the diagnostic; it uses `jq` to
  validate the shipped settings and keybindings JSON.
- **A config, data, or cache directory is missing or not writable:** create the
  reported directory and grant the current user write access. The defaults are
  `~/.config/microboss`, `~/.local/share/microboss`, and `~/.cache/microboss`;
  `MICROBOSS_CONFIG`, `MICROBOSS_DATA`, and `MICROBOSS_CACHE` can point to
  alternate locations. Rerun `microboss install` after changing these values
  if the files or tools need to be installed there.
- **`fzf` or `rg` is missing:** install the named program to enable the optional
  quick-open workflow. Without `rg`, the launcher uses its `find` fallback.

## Configuration isolation

The launcher starts Micro with the microboss config directory and does not use
or modify `~/.config/micro`. The `MICROBOSS_CONFIG`, `MICROBOSS_DATA`, and
`MICROBOSS_CACHE` variables (or their corresponding XDG defaults) control
microboss state. When diagnosing an unexpected configuration, check the values
of these variables and confirm the reported config directory contains the
microboss settings and vendored plugins.

## Logs

The launcher, doctor, and LSP setup do not create a persistent
microboss-specific log file or logs directory. The LSP plugin sends diagnostic
messages to Micro's logging facility; this distribution does not configure a
log path. The filemanager also sends some messages to that facility. Consult
Micro's own logging options if you need to capture those messages; no
microboss-specific log location is available.
