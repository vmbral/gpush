# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/).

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
