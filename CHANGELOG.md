# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/).

## [1.6.1] - 2026-12-22

### Fixed

- **`gpush telegram` no longer hangs on a missing option value.** `--token`
  or `--chat` with no value (or an empty `--token=`/`--chat=`) now exits 2
  with a clear error instead of spinning forever.
- **Missing or unusable repos files fail loudly and preserve the failure
  marker.** Plain `gpush`, `push`, `pull`, `status` and `auto` now exit
  nonzero when `~/.gpush_repos` is missing or every tracked repo directory
  is gone, instead of silently exiting 0 and clearing `~/.gpush_failed`.
  Relative entries in the repos file are rejected with a warning so they
  cannot break after the first repo `cd`.
- **`track` / `untrack` handle write failures properly.** `track` reports an
  unwritable repos file instead of claiming success; `untrack` preserves the
  file's permissions, reports failed updates, and treats a missing repos
  file as an error (exit 1) like "not tracked".
- **Watcher survives a bad `GPUSH_ASK_TIME`.** Invalid values now log a
  warning and fall back to `21:00` instead of aborting the watcher; the ask
  dialog title uses the configured time (`7:05 AM Git Push`). Its lock file
  moves to `${XDG_RUNTIME_DIR:-/tmp}` with `umask 077`, and the
  `dbus-monitor` grandchild is cleaned up on logout/TERM.
- **`get-gpush.sh` cleans its download temp dir.** `install.sh` is no longer
  `exec`'d, so the `EXIT` trap removes the temp directory after install.
- **`install.sh` prefix handling hardened.** Empty `--prefix=` is rejected,
  relative and `~/` prefixes are normalized to absolute paths, `--prefix`
  PATH warnings name the actual prefix, and the autostart entry invokes
  `gpush-watcher.sh` directly (properly escaped for spaces) instead of a
  hardcoded `/bin/bash -c` wrapper.
- **Telegram config setup no longer chmods an existing parent directory**
  (such as `$HOME`) to 700; only a newly created or the default
  `~/.config/gpush` dir is tightened. Chat ids must be an optional `-`
  followed by digits, `getUpdates` chat detection is stricter, and a
  failed test message now notes that the config was saved.
- Piped yes/no answers without a trailing newline are accepted.

### Tests

- Test suite now at 234 checks. New coverage: missing option values,
  missing/vanished repos files and failure-marker preservation, relative
  entries, `track`/`untrack` failure modes and mode preservation, install
  prefix edge cases (empty, relative, spaces), `get-gpush.sh` temp-dir
  cleanup, invalid `GPUSH_ASK_TIME`, watcher lock placement, ask dialog
  titles, custom config parent permissions, invalid chat ids, and test-send
  failure messaging. The suite also scrubs inherited `GPUSH_*` variables
  and display/session env so a user's real notification config can never be
  used by tests.

## [1.6.0] - 2026-12-21

### Added

- **`gpush telegram`: friendly Telegram setup.** Walks through @BotFather,
  prompts for the bot token, auto-detects the chat id from `getUpdates`
  after you message the bot, saves the config atomically with mode `600`,
  and sends a test message. It shows the bot's `@username` and a `t.me`
  link, retries detection, and re-prompts on a bad chat id instead of
  failing. Scriptable with `--token`, `--chat`, `--no-test`; `--show`
  prints the current config with the token masked.
- **Token handling hardened:** typed hidden, stored `600`, and passed to
  curl through stdin (`--config -`) so it never appears in `argv`/`ps`.
  A config readable by others triggers a `chmod 600` warning.

### Changed

- **Desktop notifications no longer pile up.** Success popups are off by
  default (Telegram still reports them), and failure popups reuse one
  notification id with an 8-second timeout instead of stacking critical
  alerts forever. `GPUSH_NOTIFY_DESKTOP=0|failure|all` controls them.

### Tests

- Test suite now at 167 checks (guided setup, chat detection and retry,
  `--show` masking, `--no-test`, piped token, invalid chat, permission
  warning, token-never-in-argv, desktop-popup policy).

### Docs

- README rebuilt: terminal demo (`docs/demo.svg`), badges, quick
  navigation, comparison/command/config tables, a Mermaid push-flow
  diagram, Telegram setup details, and a troubleshooting table.

## [1.5.0] - 2026-12-21

### Added

- **Telegram + desktop notifications for automatic pushes.** The silent
  auto-push used at logout now reports its result: a Telegram message on
  success (`Pushed: repo ...`) or failure, and a desktop popup when a display
  is still available. Configure with `GPUSH_TELEGRAM_TOKEN` +
  `GPUSH_TELEGRAM_CHAT`, or `token=` / `chat=` in
  `~/.config/gpush/telegram.conf`. `GPUSH_NOTIFY_SUCCESS=0` disables only the
  success message.
- **Per-remote push policy.** GitHub keeps getting every branch, while the
  school/Intra remote (`origin`) gets only the current + default branch by
  default. `GPUSH_ORIGIN_BRANCHES=both|current|default|all` overrides it
  (`all` restores the old behavior). Pulling and syncing still use every
  branch from every remote.
- Auto mode only considers a branch "needs work" for a remote it is allowed
  to push to, so held-back branches don't cause useless push attempts.

### Docs / tests

- README documents the push policy and notification setup.
- Test suite extended to 126 checks: push-policy matrix (`both`, `current`,
  `default`, `all`, no-op detection), Telegram/desktop success and failure
  notifications, config-file credentials, and `GPUSH_NOTIFY_SUCCESS=0`.

## [1.4.0] - 2026-12-20

### Fixed

- **Push retry re-pushed only the rejected remote.** After a rejected push
  the resync can move the branch, leaving remotes that had already accepted
  the previous tip behind. `push_branch` now pushes to every remote again
  after syncing, and stops retrying when a sync changes nothing (so a
  non-"remote moved" failure such as auth is reported once instead of
  retried).
- **`gpush push` prompted once per remote per branch.** Now it asks once per
  branch and names every remote it is behind.
- **`gpush track` was unusable on a fresh install:** it died with "no repos
  file ... Use: gpush track <path>" (circular). It now creates the repos
  file; `untrack` reports "not tracked" instead of silently succeeding,
  and `list` prints nothing (exit 0) when the file does not exist yet.
- **`--prefix` installs were broken for autostart:** the desktop entry,
  watcher and `gpush-auto.sh` hardcoded `~/.local/bin`. They now use the
  install prefix / resolve `gpush` next to themselves. Re-running
  `install.sh` from an already-installed location no longer copies a file
  onto itself.
- **Watcher missed 21:00 if the machine was asleep** (it checked for the
  exact minute). It now asks once a day at/after 21:00; `GPUSH_ASK_TIME`
  overrides the time. Lock file falls back to `id -un` when `$USER` is unset.
- **`auto --ask` overwrote an existing `DBUS_SESSION_BUS_ADDRESS`;** it is
  now only guessed when unset (and only when the socket exists).
- **`gpush pull` no longer prompts when no target repo has more than one
  remote** (and the check runs in the target repos, not the cwd).
- `get-gpush.sh` no longer dies under `set -e` if the script directory can't
  be resolved, and `install.sh`/`get-gpush.sh` give a clear error if `git`
  is missing.
- ShellCheck (all severities) is clean across every script.

### Added

- `gpush --version` (`-V`, `version`).
- `tests/run-tests.sh`: 82 checks against local temporary bare repos —
  targeting rules, multi-remote sync/merge/convergence, pull sources,
  conflict cleanup, install with custom prefix. No network, no user
  config, no real repos touched.
- GitHub Actions CI: `bash -n`, `shellcheck`, and the test suite on push.
- `GPUSH_ASK_TIME` for the watcher ask time.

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
  Intra on a non-current branch (e.g. `feature`) were never pulled, and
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
