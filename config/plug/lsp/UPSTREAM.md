# Upstream LSP plugin

- Source: https://github.com/AndCake/micro-plugin-lsp
- Version: v0.6.2
- Archive: https://github.com/AndCake/micro-plugin-lsp/archive/refs/tags/v0.6.2.tar.gz
- Retrieved: 2026-11-02
- Archive SHA-256: `a128438a88503dd7fe518b7a53356afd23cb93d4f877daadbc3442101e135107`

The upstream plugin is vendored here. Record subsequent local patches against
this copy and explain their purpose and upstream status in this file.

## Local patches

### Per-buffer project root URIs

- Applies to: v0.6.2
- Change: load the local root helper, derive the initialization root from the
  buffer path, and percent-encode file URI paths.
- Purpose: initialize language servers at the nested TypeScript/JavaScript
  project root and support paths containing spaces.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### React document language IDs

- Applies to: v0.6.2
- Change: send `typescriptreact` for `.tsx` buffers and `javascriptreact`
  for `.jsx` buffers in `textDocument/didOpen`; preserve the Micro filetype for
  all other extensions.
- Purpose: provide React-aware language IDs to language servers while keeping
  server selection based on Micro filetypes.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### Multiple configured servers per filetype

- Applies to: v0.6.2
- Change: start every configured server matching a filetype and cache each
  process by its command and project root.
- Purpose: allow multiple language servers to initialize for the same filetype
  while reusing a server instance for buffers in the same project root.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### Angular TypeScript server routing

- Applies to: v0.6.2
- Change: route TypeScript buffers in confidently classified Angular workspaces
  to the pinned `ngserver`, initializing at `angular.json`'s workspace root
  and passing the installed TypeScript and Angular language-service probe
  locations. External HTML templates route there only when the adjacent
  component TypeScript file explicitly names that template in `templateUrl`;
  ordinary or ambiguous HTML stays on its configured web server. Nested
  standalone TypeScript roots keep the TypeScript server.
- Purpose: avoid duplicate TypeScript diagnostics while enabling Angular-aware
  diagnostics and completion.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### Ordinary HTML server routing

- Applies to: v0.6.2
- Change: configure `vscode-html-language-server --stdio` for HTML buffers;
  explicitly associated Angular component templates continue to route only to
  `ngserver`.
- Purpose: provide HTML language features in ordinary HTML files without
  starting both HTML and Angular servers for a component template.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### Hover response display (`a288ef3`)

- Applies to: v0.6.2
- Change: render hover response text in a horizontally split `Hover` buffer
  instead of sending it to the transient info bar. Handle both markup-style
  contents with a `value` field and plain text content entries.
- Purpose: keep hover documentation readable when it is longer than an info-bar
  message and support the response shapes returned by language servers.
- Upstream status: intentionally local; no upstream report or merge is asserted.

### Bounded startup stderr log

- Applies to: v0.6.2
- Change: append language-server stderr to `MICROBOSS_DATA/logs/lsp.log`; when
  that file is at least 1 MiB, retain it as `lsp.log.1` and start a fresh log.
- Purpose: keep startup failures available for diagnosis without unbounded
  growth in the isolated Microboss data directory.
- Upstream status: intentionally local; no upstream report or merge is asserted.
