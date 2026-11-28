# Changelog

All notable changes to microboss are documented here.

## 0.1.0 — 2026-11-28

Initial release.

- Launch Micro with an isolated `microboss` configuration, leaving the user's
  `~/.config/micro` untouched. Includes VS Code-like bindings, a file explorer,
  fuzzy file search, and a soft-wrap toggle.
- Install the distribution and pinned language-server tools with the
  repeatable installer. `microboss doctor` reports dependency and configuration
  problems, and `microboss update` installs from a local checkout or prepared
  distribution with backups and rollback on installation failure.
- Provide project-aware LSP support for TypeScript, JavaScript, React, Angular,
  HTML, CSS/SCSS, JSON/JSONC, and optional FunScript. Angular routing covers
  workspace TypeScript and explicitly linked external component templates.
- Include Linux and macOS smoke-test CI coverage and documentation for setup,
  key bindings, language servers, updates, and troubleshooting.

### Limitations

- Requires an existing Micro 2.0.13+ installation and a supported Node.js
  release for the pinned language-server tools. FunScript additionally requires
  its CLI in the project or on `PATH`; `fzf` is optional for quick open.
- The vendored LSP client supports completion, hover, definition, references,
  formatting, and diagnostics; rename and code actions are not available.
- Terminal emulators may intercept or omit key chords, so several bindings use
  documented alternatives. microboss runs inside an existing terminal and does
  not embed one.
- `microboss update` installs from a local directory; it does not download or
  discover releases. Windows is best-effort through WSL.
