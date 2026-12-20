# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/).

## [1.3.0] - 2026-12-20

### Added

- **Current-directory targeting:** running `gpush` (commit/push/pull/status)
  inside a repo now acts on **just that repo** — including from a
  subdirectory of it. Running it outside any repo (e.g. at home) still
  acts on **all tracked repos**, and watcher **auto mode always acts on
  all tracked repos** (on logout / at 21:00), wherever it runs from. An
  explicit repo-path argument always wins over the current directory.

## [1.2.1] - 2026-12-14

### Fixed

- **Merge/sync only ever happened against GitHub**, and when GitHub and
  `origin` (Intra) had both moved, sequential `pull --rebase` from each
  remote ping-ponged forever: rebasing onto the second remote rewrote
  commits that came from the first, making the first remote
  non-fast-forward again — the remotes stayed diverged (same content,
  different history) and never converged.
- Sync now incorporates **both** remotes per branch: fast-forward when
  possible, rebase only when every remote tip is already an ancestor of
  the target tip (only unpublished commits are rewritten), and merge
  otherwise (preserves every published commit). One converged tip is
  then pushed to all remotes. Push-rejection retries also sync from all
  remotes, not just the rejected one.

## [1.2.0] - 2026-12-14

### Fixed

- Push/pull only synced the current branch with `origin` (Intra) and the
  other branches only with GitHub, so commits a teammate pushed only to
  Intra on a non-current branch (e.g. `naruto`) were never pulled, and
  local commits on such branches never reached Intra. Now every local
  branch is synced with every remote (`origin` + GitHub): before pushing,
  a branch that is behind a remote is pulled (`--rebase`, after asking in
  interactive mode) and then pushed everywhere.
- `gpush pull` now fetches and pulls **all** local branches from **both**
  remotes. With no argument in a terminal it asks
  `[b]oth / [o]rigin / [g]itHub`; `gpush pull origin|github|both|<remote>`
  chooses without prompting (non-interactive defaults to both).
- `gpush status` fetches first and reports ahead *and* behind per remote.

## [1.1.0] - 2026-12-14

### Added

- `get-gpush.sh` — one-script install for every platform:
  `curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash`
  (Linux, macOS, WSL2, Termux; `wget` fallback, Termux prefix auto-detected).
- README install section for Linux, Windows (WSL2), macOS, Termux/Android,
  and other systems.

### Changed

- `install.sh` now refuses bash < 4 with a platform-specific fix hint
  (stock macOS bash 3.2 is too old for gpush).

## [1.0.0] - 2026-12-14

### Added

- `gpush` — auto-commit (`git add -A` + timestamped commit) and push all
  tracked repos in one command.
- `gpush "commit message"` — same flow with your own commit message.
- Push **all branches to GitHub** and the current branch to `origin`
  (e.g. a school/vogsphere repo).
- **Ask before pull:** when a push is rejected because the remote moved,
  gpush asks `Pull (rebase) now?`, rebases, and retries. Silent mode
  rebases automatically instead of asking, and conflicts abort cleanly.
- Flexible GitHub remote detection (`github` or any `github.com` /
  `github-personal` URL) and repos without an `origin`.
- Subcommands: `push`, `pull`, `status`, `track`, `untrack`, `list`.
- Watcher (`gpush-watcher.sh`): 21:00 zenity confirmation and silent
  auto-push on logout, via `gpush-auto.sh`.
- `install.sh` — installs to `~/.local/bin`, optional `--autostart`
  login entry, `--uninstall` support, backups of replaced files.
- MIT LICENSE.
