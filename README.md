# gpush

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
- **Pushes all branches to GitHub** (not just the current one), and the
  current branch to `origin` (e.g. your school repo).
- **Asks before pulling:** if a push is rejected because the remote has new
  commits, gpush asks `Pull (rebase) now? [y/N]` per branch, rebases, and
  retries the push. On rebase conflicts it aborts cleanly and reports the
  failure instead of leaving you mid-rebase.
- **Auto mode:** in silent/watcher mode there is nobody to ask, so instead
  of prompting it automatically rebases once and retries.
- **Flexible remotes:** the GitHub remote is the one named `github`, or the
  first remote whose URL contains `github` (`github.com` or a
  `github-personal` SSH alias). Repos without an `origin` remote simply skip
  the origin step.
- **Watcher mode (optional):** asks at 21:00 with a zenity dialog, and
  auto-pushes on logout — so you never lose work by forgetting to push.
- Only bash + git required (`zenity` is optional, only for the 21:00 dialog).

## Install

```bash
./install.sh                # installs to ~/.local/bin + creates ~/.gpush_repos
./install.sh --autostart    # also install the login autostart watcher entry
```

Then make sure `~/.local/bin` is in your `PATH` and open a new terminal:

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
gpush                        # auto-commit + push tracked repos
gpush "commit message"       # same, with your message
gpush commit "msg" ~/path    # one specific repo ("commit" keyword optional)
gpush push                   # push only, no commit
gpush pull                   # fetch + pull --rebase current branch
gpush status                 # branch, dirty files, ahead/behind per remote
gpush track ~/my-project     # start tracking a repo
gpush untrack ~/my-project   # stop tracking it
gpush list                   # list tracked repos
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

For each tracked repo, `gpush` (and watcher auto-push) does:

1. **Add + commit** — if there are uncommitted changes, `git add -A` and
   commit. Message: yours (`gpush "msg"`), otherwise
   `auto-push: YYYY-MM-DD HH:MM`.
2. **Push all branches to the GitHub remote** — branch by branch, so one
   rejected branch doesn't block the others.
3. **Push the current branch to `origin`** (if an `origin` remote exists).
4. **If a push is rejected** (remote has commits you don't have locally):
   - Interactive use: asks `Pull (rebase) now?` for that branch. On *yes*,
     it checks out the branch if needed, runs `git pull --rebase`, returns
     to your original branch, and retries the push once.
   - Silent watcher mode: rebases automatically once, then retries.
   - If the rebase conflicts, it aborts (`git rebase --abort`) and reports
     the failure — resolve it manually with normal git commands.

Auto-push only touches repos that actually need it: dirty working tree, or
commits ahead of `origin` / the GitHub remote on any branch.

## Watcher / autostart

`gpush-watcher.sh` (installed by `--autostart` as
`~/.config/autostart/gpush-watcher.desktop`) stays running after login and:

- at **21:00**, pops up a zenity confirmation listing the repos that need
  pushing;
- on **logout**, catches the session-end signal and pushes silently.

It calls `gpush-auto.sh`, a thin wrapper around `gpush auto --silent|--ask`,
so the watcher always uses the current installed `gpush` — no restart needed
after updating.

Logs go to `~/.gpush.log`.

## Requirements

- `bash` and `git`
- `zenity` (optional — only for the 21:00 confirmation dialog; without it,
  the `--ask` mode quietly does nothing)

## License

MIT — see [LICENSE](LICENSE).
