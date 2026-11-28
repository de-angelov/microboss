# microboss

**microboss** is an opinionated configuration and launcher for the
[Micro](https://micro-editor.github.io/) terminal editor. It runs in an existing
terminal (including Tilix, tmux, and SSH) and keeps its settings separate from
Micro's usual `~/.config/micro` directory.

Current capabilities include a file explorer, fuzzy file search, VS Code-like
key bindings, and experimental FunScript language-server support. TypeScript,
React, and Angular language-server support is planned and is not available yet.

## Install and launch

Install Micro 2.0.13 or newer, Node.js, and npm first. From a clone of this
repository, run:

```sh
./scripts/install.sh
microboss path/to/project
```

The installer copies the microboss configuration, installs the `microboss`
launcher into `~/.local/bin`, and installs the pinned language-server toolchain.
Make sure `~/.local/bin` is on your `PATH`. To install the configuration and
launcher without the toolchain, use `./scripts/install.sh --no-tools`. For
development, `./scripts/install.sh --dev` links the configuration to this
checkout. Run `./scripts/install.sh --help` for all options.

FunScript support requires the `funscript` executable in the project or on
`PATH`. See [FunScript setup and usage](docs/funscript.md). Open a project
folder with `microboss path/to/project`, or launch a file with
`microboss path/to/file.fun`. A plain `microboss` command starts Micro in the
current directory.

## Commands

Available launcher commands:

| Command | Purpose |
| --- | --- |
| `microboss` | Launch Micro with the isolated microboss configuration. |
| `microboss install [options]` | Run the installer. |
| `microboss version` | Print the distribution version. |
| `microboss keys` | Print the keymap reference. |

Commands such as `microboss update`, `microboss doctor`, and `microboss lsp` are
planned and are not implemented yet. TypeScript and Angular language-server
integration is also planned.

## Documentation

- [Keymap](docs/keymap.md)
- [FunScript language server](docs/funscript.md)
- [Language-server configuration](docs/lsp.md)
- [Architecture and installation details](docs/architecture.md)

## Development

See [PLAN.md](PLAN.md) for project planning and
[slopboss/README.md](slopboss/README.md) for the board workflow.
