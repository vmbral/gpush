<p align="center">
  <img src="docs/demo.svg" alt="gpush terminal demo: status, push and Telegram setup" width="900">
</p>

<h1 align="center">gpush</h1>

<p align="center"><b>Add → commit → push, for all your repos, in one word.</b></p>

<p align="center">
  <a href="https://github.com/vmbral/gpush/actions/workflows/ci.yml"><img src="https://github.com/vmbral/gpush/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/vmbral/gpush/tags"><img src="https://img.shields.io/github/v/tag/vmbral/gpush?label=tag" alt="latest tag"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/vmbral/gpush" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/bash-%E2%89%A54-blue" alt="bash 4+">
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20macOS%20%7C%20WSL2%20%7C%20Termux-informational" alt="platforms">
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#install">Install</a> ·
  <a href="#commands">Commands</a> ·
  <a href="#telegram-notifications">Telegram</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

---

`gpush` is a small bash tool for people who work on the same project from
multiple remotes (for example a school server like 1337/vogsphere **and**
GitHub) and keep several repos around. Instead of repeating `git add` /
`commit` / `push` for every repo and every branch, you run one command and it
does the rest — and if a push is rejected because a remote moved, it **asks
you before pulling**.

```bash
gpush                            # auto-commit (timestamped) + push
gpush "fix push_swap segfault"    # same, with your commit message
```

## Why gpush?

`gpush` is not a replacement for git. It automates one specific loop: *many
repos, two remotes, and a teammate who pushes to only one of them.*

| The situation | Plain git | gpush |
| --- | --- | --- |
| Commit + push 5 repos | a loop of `cd`, `add`, `commit`, `push` | `gpush` |
| Two remotes (Intra + GitHub) | push each branch twice | syncs both, pushes by policy |
| Teammate pushed only to Intra | you find out on the next rejected push | asks once, syncs from **both** |
| Forgot to push before logout | work stays local | watcher pushes on logout |
| Which branch is behind where? | `status` per repo and branch | `gpush status` |
| New machine / new repo | configure each remote | `gpush track <path>` |

## Features

| | Feature |
| --- | --- |
| ⚡ | **One command** does add + commit + push for every tracked repo. |
| 🔀 | **Every branch to GitHub, only what matters to the school remote** — `origin` (e.g. Intra) gets the current + default branch by default (`GPUSH_ORIGIN_BRANCHES` changes it). |
| 🧠 | **Asks once per branch** before syncing, then syncs from **all** remotes: fast-forward or safe rebase when possible, merge when the remotes have diverged. |
| 🛡️ | **Never leaves you mid-merge/rebase** on a conflict: it aborts cleanly and reports the failure. |
| 🎯 | **Smart targeting** — inside a repo it acts on just that repo; at home (outside any repo) it acts on all tracked repos; an explicit path always wins. |
| 🔔 | **Tells you what happened** after an automatic push: Telegram, optional desktop popup, and a failure marker for the next run. |
| 🤖 | **Guided Telegram setup** with `gpush telegram` (bot validation, chat-id detection, test message). |
| 🌙 | **Watcher mode (optional)** asks once a day and pushes on logout. |
| 🪶 | **Tiny** — bash + git only, no dependencies beyond the optional ones. |

## Quick start

```bash
# install
curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash

# tell gpush which repos to manage
gpush track ~/GNL
gpush track ~/push_swap

# from now on
gpush                    # commit + push everything that changed
gpush "fix segfault"     # same, with your message
gpush status             # where am I ahead/behind?
```

Run `gpush` inside a repo to act on just that repo, or at home to act on all
tracked repos.

## Install

### Requirements

| Need | Why |
| --- | --- |
| `bash` ≥ 4 | gpush is a bash script (`mapfile`, arrays) |
| `git` | the whole point |
| `curl` | only for Telegram notifications |
| `zenity` | only for the daily watcher dialog |
| `flock` | only for the watcher (util-linux on Linux) |
| `notify-send` | only for desktop popups (libnotify) |

`get-gpush.sh` and `install.sh` check the bash version and tell you how to fix
it if it is too old.

### One-line install (all platforms)

```bash
curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash
```

This installs to `~/.local/bin` (`$PREFIX/bin` on Termux) and creates
`~/.gpush_repos` if missing. Add the login watcher on Linux desktops with:

```bash
curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash -s -- --autostart
```

No `curl`? It falls back to `wget`. Prefer a clone? See the platform notes
below.

<details>
<summary><b>Linux (any distro, incl. Raspberry Pi / ChromeOS)</b></summary>

```bash
sudo apt install git bash        # Debian/Ubuntu; other distros: your package manager
git clone https://github.com/vmbral/gpush.git
cd gpush
./install.sh                     # installs to ~/.local/bin + creates ~/.gpush_repos
./install.sh --autostart         # optional: login watcher (GNOME/desktop autostart)
```

</details>

<details>
<summary><b>Windows — use WSL2</b></summary>

gpush is a bash script, so run it inside WSL2, not PowerShell/cmd:

```powershell
wsl --install -d Ubuntu          # in PowerShell, once; then open Ubuntu
```

```bash
# inside Ubuntu (WSL)
sudo apt install git bash
git clone https://github.com/vmbral/gpush.git
cd gpush && ./install.sh
```

Inside WSL you need your own SSH keys for GitHub/school (`ssh-keygen`, add the
public key on GitHub) — Windows' keys are separate. Git Bash from
git-scm.com generally works too, but WSL2 is the supported path.

</details>

<details>
<summary><b>macOS</b></summary>

macOS ships bash 3.2, which is too old (`mapfile`). Install a modern bash:

```bash
brew install bash git            # https://brew.sh if brew is missing
# make sure brew's bash wins over /bin/bash:
echo $PATH | grep -q "/opt/homebrew/bin\|/usr/local/bin" && echo OK
git clone https://github.com/vmbral/gpush.git
cd gpush && ./install.sh         # no --autostart on macOS (that's Linux/GNOME)
bash --version                   # confirm 4.x or 5.x
```

</details>

<details>
<summary><b>Android — Termux</b></summary>

```bash
pkg install git bash
git clone https://github.com/vmbral/gpush.git
cd gpush
./install.sh --prefix="$PREFIX/bin"   # Termux puts commands in $PREFIX/bin
gpush track ~/my-project              # set git identity once: git config --global user.name/email
```

No autostart/watcher desktop entry on Termux.

</details>

<details>
<summary><b>Other systems (FreeBSD, etc.)</b></summary>

Same as Linux: install `bash` ≥ 4 and `git` with your package manager (e.g.
`pkg install bash git`), then `./install.sh`. Skip `--autostart` unless your
desktop supports `~/.config/autostart`.

</details>

### PATH and the shadowing gotcha

Make sure the install prefix is in your `PATH`, then open a new terminal:

```bash
echo $PATH | grep -q "$HOME/.local/bin" && echo OK || echo "add ~/.local/bin to PATH"
```

> ⚠️ If you previously defined your own `gpush` alias/function (e.g. in
> `~/.zshrc`), remove it — shell functions win over `PATH`. Check with
> `type gpush`; it should print `gpush is /home/<you>/.local/bin/gpush`.

### Uninstall

Removes the scripts and the autostart entry, keeps `~/.gpush_repos`:

```bash
./install.sh --uninstall
```

## Commands

| Command | What it does |
| --- | --- |
| `gpush` | Add + commit (timestamped) + push. Inside a repo: that repo. Outside: all tracked. |
| `gpush "message"` | Same, with your commit message. |
| `gpush commit "msg" ~/path` | Same for one repo (`commit` keyword optional). |
| `gpush push [path]` | Push only, no commit. |
| `gpush pull [remote] [path]` | Fetch + sync all local branches. `remote`: `both` (default), `origin`, `github`, or a name. |
| `gpush status [path]` | Fetch, then show branch, dirty files, ahead/behind per remote. |
| `gpush track <path>...` / `add` | Add repo(s) to `~/.gpush_repos` (creates the file). |
| `gpush untrack <path>` / `remove` | Remove a repo (exit 1 if it wasn't tracked). |
| `gpush list` | List tracked repos. |
| `gpush telegram` | Guided Telegram setup (`--token`, `--chat`, `--no-test`, `--show`). |
| `gpush auto --silent\|--ask` | Watcher mode: always all tracked repos, wherever it runs. |
| `gpush --version` / `-V` | Print the version. |
| `gpush --help` | Full usage text. |

### Targeting rules

| You run gpush… | It acts on |
| --- | --- |
| inside a repo (or a subdirectory) | **just that repo** |
| outside any repo (e.g. at home) | **all tracked repos** |
| with an explicit `[repo-path]` | **that path** (wins over cwd) |
| through watcher `auto` | **all tracked repos** |

`$HOME` itself never counts as “inside a repo”, so running `gpush` at home
means all tracked repos.

### Push policy (GitHub vs school/Intra)

GitHub always gets every branch. The non-GitHub remote (`origin`, e.g.
Intra) only gets the branches you choose:

| `GPUSH_ORIGIN_BRANCHES` | Branches pushed to `origin` |
| --- | --- |
| `both` (default) | current branch + default branch (`master`/`main`) |
| `current` | current branch only |
| `default` | default branch only |
| `all` | every branch (old behavior) |

Pulling and syncing still use **every branch from every remote** regardless
of this setting, so you never miss a teammate's branch.

## Telegram notifications

Automatic pushes (logout/watcher silent mode) report their result. Set up Telegram with:

```bash
gpush telegram
```

It:

1. walks you through creating a bot with **@BotFather**;
2. validates the token and shows your bot's **@username + t.me link**;
3. detects your **chat id** from `getUpdates` after you message the bot
   (retries, and lets you paste it instead);
4. saves `~/.config/gpush/telegram.conf` atomically with mode **600**;
5. sends a **test message**.

Other forms:

```bash
gpush telegram --show                 # path, mode, masked token, chat id
gpush telegram --token T --chat ID     # non-interactive
gpush telegram --no-test              # save now, test later
gpush telegram --test                 # send a test with the saved config
```

### What gets sent

| Event | Telegram | Desktop popup | `~/.gpush_failed` |
| --- | --- | --- | --- |
| Automatic push OK | ✅ | only with `GPUSH_NOTIFY_DESKTOP=all` | cleared |
| Automatic push failed | ✅ | ✅ unless `GPUSH_NOTIFY_DESKTOP=0` | written |
| Interactive `gpush` | — | — | warns if a previous auto-push failed |

### Token safety

- Typed **hidden** in the terminal.
- Stored in a **600** file inside a **700** directory.
- Sent to curl through **stdin** (`--config -`), so it never shows up in
  `ps`/`argv`.
- A config readable by others triggers a `chmod 600` warning.

To get a chat id without the guided flow, message **@userinfobot**.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `GPUSH_REPOS_FILE` | `~/.gpush_repos` | tracked repos, one absolute path per line |
| `GPUSH_ORIGIN_BRANCHES` | `both` | `both` / `current` / `default` / `all` for the school remote |
| `GPUSH_TELEGRAM_CONFIG` | `~/.config/gpush/telegram.conf` | Telegram token/chat file |
| `GPUSH_TELEGRAM_TOKEN` | — | bot token (wins over the file) |
| `GPUSH_TELEGRAM_CHAT` | — | chat id (wins over the file) |
| `GPUSH_NOTIFY_SUCCESS` | `1` | `0` disables the success notification |
| `GPUSH_NOTIFY_DESKTOP` | `failure` | `0` / `failure` / `all` for desktop popups |
| `GPUSH_ASK_TIME` | `21:00` | watcher ask time (`HH:MM`) |

Environment variables must be visible to the watcher to affect logout pushes.

## How it works

```mermaid
flowchart TD
    A([gpush]) --> B{Inside a git repo?}
    B -- yes --> C[that repo only]
    B -- no --> D[all tracked repos]
    C --> E[git add -A + commit]
    D --> E
    E --> F[fetch both remotes]
    F --> G[next local branch]
    G --> H{behind / diverged<br/>from a remote?}
    H -- yes --> I[ask once per branch,<br/>sync from all remotes<br/>ff / rebase / merge]
    H -- no --> J{push policy}
    I --> J
    J -- GitHub --> K[push every branch]
    J -- origin / Intra --> L[current + default branch]
    K --> M[Telegram / desktop /<br/>failure marker]
    L --> M
    M --> N{more branches?}
    N -- yes --> G
    N -- no --> O([done])
```

For each target repo, `gpush` (and watcher auto-push) does:

1. **Add + commit** — if there are uncommitted changes, `git add -A` and
   commit. Message: yours (`gpush "msg"`), otherwise
   `auto-push: YYYY-MM-DD HH:MM`.
2. **Sync every branch with every remote**, branch by branch, so one bad
   branch doesn't block the others:
   - If the branch is behind a remote (a teammate pushed only to Intra, or
     only to GitHub, on any branch), it asks **once** for that branch, syncs
     it from **all** remotes, then pushes.
   - Fast-forward when possible; rebase only when it can't rewrite published
     commits; merge when the remotes diverged from each other.
   - If a push is still rejected (the remote moved in between), it syncs and
     pushes again, up to 3 attempts. It stops early if a sync changed
     nothing (e.g. auth failure).
   - On conflict it aborts (`git merge --abort` / `git rebase --abort`) and
     reports the failure instead of leaving you mid-merge.
3. **Push by policy** (see the table above) and **notify** about automatic runs.

Auto-push only touches repos that need it: dirty working tree, a branch
behind/diverged from a remote, or a branch that differs from a remote it is
allowed to push to. A branch held back from `origin` by policy alone does not
count.

## Watcher / autostart

`gpush-watcher.sh` (installed by `--autostart` as
`~/.config/autostart/gpush-watcher.desktop`) stays running after login and:

- once a day at/after **21:00** (default; `GPUSH_ASK_TIME=HH:MM` overrides),
  pops up a zenity confirmation listing the repos that need pushing. It
  triggers any time after that if the machine was asleep at 21:00, not only
  during that exact minute;
- on **logout**, catches the session-end signal, pushes silently, and sends
  the result notification (Telegram/desktop) so you know it went through.

It calls `gpush-auto.sh`, a thin wrapper around `gpush auto --silent|--ask`
that finds `gpush` next to itself (so `--prefix` installs work) and always
uses the current installed version.

Logs go to `~/.gpush.log`.

## Tests and CI

```bash
bash tests/run-tests.sh
```

The suite runs against local temporary bare repos: **no network, no global
git config, and nothing in your real repos is touched**. It currently covers
234 checks: targeting, multi-remote sync/merge/convergence, pull sources,
conflict cleanup, push-policy matrix, Telegram/desktop notifications,
Telegram setup and token handling, repos-file failure handling, installs
with custom prefixes, and watcher validation.

CI (`.github/workflows/ci.yml`) runs `bash -n`, `shellcheck` and the full
suite on every push and pull request.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `gpush: command not found` | Add `~/.local/bin` to `PATH` and open a new terminal. |
| The wrong gpush runs | `type gpush`; remove any alias/function with that name. |
| `mapfile: command not found` on macOS | macOS bash is 3.2: `brew install bash` and use it. |
| “Nothing to push” but I have changes | You're inside a repo (only that repo is targeted), or the branch is held back from Intra: try `GPUSH_ORIGIN_BRANCHES=all`. |
| Push rejected | Let gpush sync when it asks. On a conflict, resolve manually; gpush already aborted the merge/rebase. |
| Telegram message never arrives | `gpush telegram --show`, then `gpush telegram --test`. Message the bot first, check `curl` and the network. |
| Too many desktop popups | `GPUSH_NOTIFY_DESKTOP=0` (Telegram and `~/.gpush_failed` still work). |
| Watcher never asks | Check `zenity`, `DISPLAY`, and `GPUSH_ASK_TIME`; read `~/.gpush.log`. |
| Logout push did nothing | `~/.gpush.log` has the reason (network, SSH key, remote). |
| `telegram.conf is mode 644` warning | `chmod 600 ~/.config/gpush/telegram.conf`. |

## Project layout

```text
gpush                    # main CLI: commit/push/pull/status/track/telegram/auto
gpush-auto.sh            # watcher helper: exec gpush auto --silent|--ask
gpush-watcher.sh         # autostart watcher: daily ask + logout push
install.sh               # local installer / uninstaller (--prefix, --autostart)
get-gpush.sh             # curl | bash bootstrap
tests/run-tests.sh       # 234-check regression suite (local bare repos)
.github/workflows/ci.yml # bash -n + shellcheck + tests
docs/demo.svg            # the terminal demo at the top
```

## License

MIT — see [LICENSE](LICENSE).
