# gpush

![CI](https://github.com/vmbral/gpush/actions/workflows/ci.yml/badge.svg)

**Add → commit → push, for all your repos, in one word.**

`gpush` is a small bash tool for people who work on the same project from
multiple remotes (for example a school server like 1337/vogsphere **and**
GitHub). Instead of repeating `git add` / `commit` / `push` for every repo
and every branch, you run one command and it does the rest — and if a push
is rejected because a remote moved, it **asks you before pulling**.

```bash
gpush                    # auto-commit (timestamped message) + push everywhere
gpush "fix push_swap segfault"   # same, with your commit message
```

## Features

- **One command does add + commit + push** for every tracked repo.
- **Pushes all branches to every remote** — `origin` (e.g. your school
  repo) *and* GitHub (not just the current branch to `origin`).
- **Asks before syncing:** before pushing a branch, gpush fetches both
  remotes; if the branch is behind either one (e.g. a teammate pushed only
  to Intra, or only to GitHub), it asks per branch and syncs from **both**
  remotes — fast-forward / rebase when safe, merge when the remotes have
  diverged from each other (a plain rebase onto the second remote would
  rewrite commits from the first and the remotes would never converge).
  A rejected push does the same sync from all remotes. On conflicts it
  aborts cleanly and reports the failure instead of leaving you mid-rebase.
- **`gpush pull` pulls every local branch from both remotes** (or asks
  `[b]oth / [o]rigin / [g]itHub`; pass `gpush pull origin|github|both`
  to choose without the prompt). Repos with only one remote skip the prompt.
- **Auto mode:** in silent/watcher mode there is nobody to ask, so instead
  of prompting it automatically syncs and pushes.
- **Flexible remotes:** the GitHub remote is the one named `github`, or the
  first remote whose URL contains `github` (`github.com` or a
  `github-personal` SSH alias). Repos without an `origin` remote simply skip
  the origin step.
- **Watcher mode (optional):** asks once a day at/after 21:00 with a zenity
  dialog (`GPUSH_ASK_TIME` overrides the time), and auto-pushes on logout —
  so you never lose work by forgetting to push.
- Only bash ≥ 4 + git required (`zenity` is optional, only for the daily
  dialog; `flock` is only needed for the watcher).

## Install

**Requirements on every platform:** `bash` ≥ 4 and `git`.
(`get-gpush.sh` / `install.sh` check the bash version and tell you how to fix it.)

### Quick install — one script, every platform

In a terminal (Linux, macOS, WSL2, or Termux — on Windows use your WSL Ubuntu terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash
```

This downloads the latest gpush and installs it (`~/.local/bin`, or
`$PREFIX/bin` on Termux), and creates `~/.gpush_repos` if missing.
Add `--autostart` (Linux desktops) like this:

```bash
curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash -s -- --autostart
```

No `curl`? The script falls back to `wget`. Prefer doing it manually?
Use the `git clone` + `./install.sh` method for your platform below.

### Linux (any distro, incl. Raspberry Pi / ChromeOS)

```bash
sudo apt install git bash        # Debian/Ubuntu; other distros: your package manager
git clone https://github.com/vmbral/gpush.git
cd gpush
./install.sh                     # installs to ~/.local/bin + creates ~/.gpush_repos
./install.sh --autostart         # optional: login watcher (GNOME/desktop autostart)
```

### Windows — use WSL2 (recommended)

gpush is a bash script, so on Windows run it inside WSL2, not PowerShell/cmd:

```powershell
wsl --install -d Ubuntu          # in PowerShell, once; then open Ubuntu
```

```bash
# inside Ubuntu (WSL)
sudo apt install git bash
git clone https://github.com/vmbral/gpush.git
cd gpush && ./install.sh
```

Note: inside WSL you need your own SSH keys for GitHub/school
(`ssh-keygen`, add the public key on GitHub) — Windows' keys are separate.
Git Bash (from git-scm.com) generally works too, but WSL2 is the supported path.

### macOS

macOS ships bash 3.2, which is **too old** for gpush (`mapfile`). Install a
modern bash with Homebrew first; `install.sh` will refuse otherwise:

```bash
brew install bash git            # https://brew.sh if brew is missing
# make sure brew's bash wins over /bin/bash:
echo $PATH | grep -q "/opt/homebrew/bin\|/usr/local/bin" && echo OK
git clone https://github.com/vmbral/gpush.git
cd gpush && ./install.sh         # no --autostart on macOS (that's Linux/GNOME)
bash --version                   # confirm it prints 4.x or 5.x
```

### Android — Termux

```bash
pkg install git bash
git clone https://github.com/vmbral/gpush.git
cd gpush
./install.sh --prefix="$PREFIX/bin"   # Termux puts commands in $PREFIX/bin
gpush track ~/my-project              # set git identity once: git config --global user.name/email
```

(No autostart/watcher desktop entry on Termux.)

### Other systems (FreeBSD, etc.)

Same as Linux: install `bash` ≥ 4 and `git` with your package manager
(e.g. `pkg install bash git`), then `./install.sh`. Skip `--autostart`
unless your desktop supports `~/.config/autostart`.

Then make sure the install prefix is in your `PATH` and open a new terminal:

```bash
echo $PATH | grep -q "$HOME/.local/bin" && echo OK || echo "add ~/.local/bin to PATH"
```

> ⚠️ **Shadowing gotcha:** if you previously defined your own `gpush`
> alias/function (e.g. in `~/.zshrc`), remove it — shell functions take
> priority over `PATH` and will shadow this binary. Check with `type gpush`;
> it should print `gpush is /home/<you>/.local/bin/gpush`.

Uninstall (removes the scripts and autostart entry, keeps `~/.gpush_repos`):

```bash
./install.sh --uninstall
```

## Usage

```bash
gpush                        # auto-commit + push. Inside a repo: just that
                             # repo. Outside one (e.g. at home): all tracked.
                             # Watcher auto mode always does all tracked.
gpush "commit message"       # same, with your message
gpush commit "msg" ~/path    # one specific repo ("commit" keyword optional)
gpush push                   # push only, no commit
gpush pull                   # fetch + pull --rebase all branches from both
                             # remotes (asks both/origin/GitHub in a terminal)
gpush pull origin            # pull from origin (e.g. Intra) only
gpush pull github            # pull from the GitHub remote only
gpush status                 # fetch, then branch, dirty, ahead/behind per remote
gpush track ~/my-project     # start tracking a repo (creates the file if missing)
gpush untrack ~/my-project   # stop tracking it
gpush list                   # list tracked repos
gpush --version              # print version
gpush --help                 # full usage
```

## Configuration

Tracked repos are listed one absolute path per line in `~/.gpush_repos`:

```
/home/you/GNL
/home/you/push_swap
```

Add or remove them with `gpush track` / `gpush untrack` (or edit the file
directly). Set the `GPUSH_REPOS_FILE` environment variable to use a
different file.

## How it works

Target selection: an explicit repo path wins; otherwise, if you run `gpush`
inside a repo it acts on **just that repo**, and if you run it outside any
repo (e.g. at home) it acts on **all tracked repos**. Watcher auto mode
(on logout / 21:00) always acts on all tracked repos.

For each target repo, `gpush` (and watcher auto-push) does:

1. **Add + commit** — if there are uncommitted changes, `git add -A` and
   commit. Message: yours (`gpush "msg"`), otherwise
   `auto-push: YYYY-MM-DD HH:MM`.
2. **Sync every branch with every remote** (`origin` and the GitHub
   remote), branch by branch, so one rejected branch doesn't block the
   others:
   - If the branch is behind a remote (e.g. a teammate pushed only to
     Intra, or only to GitHub, on any branch — not just your current one),
     it first asks, syncs that branch from **all** remotes (fast-forward,
     safe rebase, or merge when the remotes diverged from each other),
     and only then pushes.
   - Otherwise it pushes the branch to each remote. If a push is still
     rejected (the remote moved in between), it syncs from all remotes and
     pushes every remote again (a resync can move the tip, so remotes
     already pushed get the new one too).
   - Silent watcher mode: syncs automatically instead of asking.
   - If a sync conflict happens, it aborts (`git merge --abort` /
     `git rebase --abort`) and reports the failure — resolve it manually
     with normal git commands.

Auto-push only touches repos that actually need it: dirty working tree, or
any local branch differing from (ahead of, behind, or not yet pushed to)
`origin` / the GitHub remote.

## Watcher / autostart

`gpush-watcher.sh` (installed by `--autostart` as
`~/.config/autostart/gpush-watcher.desktop`) stays running after login and:

- once a day at/after **21:00** (default; `GPUSH_ASK_TIME=HH:MM` overrides),
  pops up a zenity confirmation listing the repos that need pushing — it
  triggers any time after that if the machine was asleep at 21:00, not only
  during that exact minute;
- on **logout**, catches the session-end signal and pushes silently.

It calls `gpush-auto.sh`, a thin wrapper around `gpush auto --silent|--ask`,
which finds `gpush` next to itself (`--prefix` installs work), so the watcher
always uses the current installed `gpush` — no restart needed after updating.

Logs go to `~/.gpush.log`.

## Tests

```bash
bash tests/run-tests.sh
```

Runs the full suite against local temporary bare repos — no network, no
global git config, and nothing in your real repos is touched. CI runs it
plus `bash -n` and `shellcheck` on every push.

## Requirements

- `bash` ≥ 4 and `git`
- `zenity` (optional — only for the daily confirmation dialog; without it,
  the `--ask` mode quietly does nothing)
- `flock` (only for the watcher; part of util-linux on Linux)

## License

MIT — see [LICENSE](LICENSE).
