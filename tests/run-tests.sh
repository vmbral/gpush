#!/usr/bin/env bash
# gpush test suite: targeting rules + multi-remote sync/merge + pull sources.
# Runs entirely against local bare repos in a temp dir: no network, no user
# config (HOME and global git config are redirected), no real remotes touched.
# Usage: bash tests/run-tests.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GPUSH="$ROOT/gpush"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/gpush-tests.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="GPush Test" GIT_AUTHOR_EMAIL="test@example.com"
export GIT_COMMITTER_NAME="GPush Test" GIT_COMMITTER_EMAIL="test@example.com"
export GIT_TERMINAL_PROMPT=0
export GPUSH_REPOS_FILE="$TMP/default-repos"; : > "$GPUSH_REPOS_FILE"

FAILS=0; PASS=0
ok()   { PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
bad()  { FAILS=$((FAILS+1)); printf 'FAIL %s\n' "$1"; }
assert_eq() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected [$2] got [$3])"; fi; }
assert_ne() { if [ "$2" != "$3" ]; then ok "$1"; else bad "$1 (both [$2])"; fi; }
assert_contains() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (missing [$3] in: $2)" ;; esac; }
assert_not_contains() { case "$2" in *"$3"*) bad "$1 (unexpected [$3])" ;; *) ok "$1" ;; esac; }

sha() { git -C "$1" rev-parse -q --verify "$2^{commit}" 2>/dev/null; }
commit_file() { # repo file content message
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add "$2"
  git -C "$1" commit -q -m "$4"
}
OUTFILE="$TMP/last.out"

# ---------------------------------------------------------------------------
# Multi-remote world: bare "intra" (WORK's remote origin) + bare "github"
# (WORK's remote github), branches master/naruto/awdi. WORK is cloned from
# intra and is on awdi. make_world NAME -> sets W GH INTRA WORK BASE_NARUTO.
# Teammate pushes are made through mate_intra / mate_gh (separate clones of
# each bare, so there is never remote-tracking ambiguity).
# ---------------------------------------------------------------------------
make_world() {
  W="$TMP/$1"; GH="$W/github.git"; INTRA="$W/intra.git"; WORK="$W/work"
  mkdir -p "$W"
  git init -q --bare -b master "$GH"
  git init -q --bare -b master "$INTRA"
  local seed="$W/seed"
  git init -q -b master "$seed"
  commit_file "$seed" base.txt "base" "base"
  git -C "$seed" remote add origin "$INTRA"
  git -C "$seed" remote add github "$GH"
  git -C "$seed" checkout -q -b naruto; commit_file "$seed" naruto.txt "naruto base" "naruto base"
  git -C "$seed" checkout -q -b awdi;   commit_file "$seed" awdi.txt "awdi base" "awdi base"
  git -C "$seed" push -q origin --all
  git -C "$seed" push -q github --all
  git clone -q "$INTRA" "$WORK"
  git -C "$WORK" remote add github "$GH"
  git -C "$WORK" fetch -q github
  git -C "$WORK" checkout -q -b naruto origin/naruto
  git -C "$WORK" checkout -q -b awdi origin/awdi
  BASE_NARUTO=$(sha "$seed" naruto)
}

# teammate_commit <intra|github> <branch> <file> <content> <message>
teammate_commit() {
  local side="$1" branch="$2" file="$3" content="$4" msg="$5"
  local bare dir
  if [ "$side" = "github" ]; then bare="$GH"; dir="$W/mate-gh"
  else bare="$INTRA"; dir="$W/mate-intra"; fi
  if [ ! -d "$dir" ]; then git clone -q "$bare" "$dir"; fi
  if git -C "$dir" show-ref -q --verify "refs/heads/$branch"; then
    git -C "$dir" checkout -q "$branch"
  else
    git -C "$dir" checkout -q -b "$branch" "origin/$branch"
  fi
  commit_file "$dir" "$file" "$content" "$msg"
  git -C "$dir" push -q origin "$branch"
}

echo "== version / help"
OUT=$("$GPUSH" --version 2>&1); RC=$?
assert_eq "--version rc" 0 "$RC"
assert_contains "--version format" "$OUT" "gpush 1."
OUT=$("$GPUSH" --help 2>&1)
assert_contains "--help usage" "$OUT" "Usage:"

echo "== multi-remote sync"

# B1: pull with EOF stdin defaults to BOTH remotes, ALL branches
make_world b1
teammate_commit intra  naruto m.txt m "mate intra naruto"
INTRA_NARUTO=$(sha "$INTRA" refs/heads/naruto)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
printf '' | "$GPUSH" pull "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B1 pull rc" 0 "$RC"
assert_eq "B1 naruto pulled from intra" "$INTRA_NARUTO" "$(sha "$WORK" naruto)"
assert_eq "B1 master pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"
assert_eq "B1 still on awdi" "awdi" "$(git -C "$WORK" symbolic-ref --short HEAD)"
assert_eq "B1 tree clean" "" "$(git -C "$WORK" status --porcelain)"

# B2/B3: explicit pull source (github only / origin only)
make_world b2
teammate_commit intra  naruto m.txt m "mate intra naruto"
INTRA_NARUTO=$(sha "$INTRA" refs/heads/naruto)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
"$GPUSH" pull github "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B2 pull github rc" 0 "$RC"
assert_eq "B2 master pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"
assert_ne "B2 naruto NOT pulled from intra" "$INTRA_NARUTO" "$(sha "$WORK" naruto)"
make_world b3
teammate_commit intra  naruto m.txt m "mate intra naruto"
INTRA_NARUTO=$(sha "$INTRA" refs/heads/naruto)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
"$GPUSH" pull origin "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B3 pull origin rc" 0 "$RC"
assert_eq "B3 naruto pulled from intra" "$INTRA_NARUTO" "$(sha "$WORK" naruto)"
assert_ne "B3 master NOT pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"

# B4: with the all-branches policy, push sends a NON-current branch to BOTH remotes
make_world b4
git -C "$WORK" checkout -q naruto; commit_file "$WORK" local.txt "l" "local naruto"; git -C "$WORK" checkout -q awdi
LP=$(sha "$WORK" naruto)
GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B4 push rc" 0 "$RC"
assert_eq "B4 naruto on intra" "$LP" "$(sha "$INTRA" refs/heads/naruto)"
assert_eq "B4 naruto on github" "$LP" "$(sha "$GH" refs/heads/naruto)"

# B5: branch behind GITHUB-only: one prompt, syncs, pushes to both
make_world b5
teammate_commit github naruto g.txt g "mate github only"
GH_TIP=$(sha "$GH" refs/heads/naruto)
printf 'y\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B5 push rc" 0 "$RC"
assert_eq "B5 intra synced to github tip" "$GH_TIP" "$(sha "$INTRA" refs/heads/naruto)"
assert_eq "B5 github unchanged" "$GH_TIP" "$(sha "$GH" refs/heads/naruto)"

# B6: remotes diverged from each other + local ahead: one prompt, merge,
# both remotes converge on the same tip, all commits preserved
make_world b6
teammate_commit intra  naruto i.txt i "mate intra side"
teammate_commit github naruto g.txt g "mate github side"
git -C "$WORK" checkout -q naruto; commit_file "$WORK" local.txt "l" "my local side"; git -C "$WORK" checkout -q awdi
printf 'y\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B6 push rc" 0 "$RC"
assert_eq "B6 intra==github naruto" "$(sha "$INTRA" refs/heads/naruto)" "$(sha "$GH" refs/heads/naruto)"
assert_eq "B6 local==intra naruto" "$(sha "$WORK" naruto)" "$(sha "$INTRA" refs/heads/naruto)"
LOG=$(git -C "$WORK" log --format=%s naruto 2>/dev/null)
assert_contains "B6 has local side" "$LOG" "my local side"
assert_contains "B6 has intra side" "$LOG" "mate intra side"
assert_contains "B6 has github side" "$LOG" "mate github side"
assert_eq "B6 back on awdi" "awdi" "$(git -C "$WORK" symbolic-ref --short HEAD)"

# B7: declining the sync skips pushing the stale branch, rc nonzero, remotes untouched
make_world b7
teammate_commit intra naruto m.txt m "mate naruto"
INTRA_NARUTO=$(sha "$INTRA" refs/heads/naruto)
git -C "$WORK" checkout -q naruto; commit_file "$WORK" local.txt "l" "local naruto"; git -C "$WORK" checkout -q awdi
printf 'n\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_ne "B7 push rc nonzero" "0" "$RC"
assert_eq "B7 github naruto unchanged" "$BASE_NARUTO" "$(sha "$GH" refs/heads/naruto)"
assert_eq "B7 intra naruto unchanged" "$INTRA_NARUTO" "$(sha "$INTRA" refs/heads/naruto)"

# B8: silent auto mode syncs diverged branches without prompting
make_world b8
teammate_commit intra naruto m.txt m "mate naruto"
git -C "$WORK" checkout -q naruto; commit_file "$WORK" local.txt "l" "local naruto work"; git -C "$WORK" checkout -q awdi
printf '%s\n' "$WORK" > "$W/repos"
GPUSH_REPOS_FILE="$W/repos" GPUSH_ORIGIN_BRANCHES=all "$GPUSH" auto --silent >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B8 auto rc" 0 "$RC"
assert_eq "B8 intra==github naruto" "$(sha "$INTRA" refs/heads/naruto)" "$(sha "$GH" refs/heads/naruto)"
LOG=$(git -C "$WORK" log --format=%s naruto 2>/dev/null)
assert_contains "B8 local work kept" "$LOG" "local naruto work"
assert_contains "B8 mate work kept" "$LOG" "mate naruto"

# B9: conflicting remote edits abort cleanly, leave no merge/rebase state
make_world b9
teammate_commit intra  naruto naruto.txt "intra version"  "intra edits naruto.txt"
teammate_commit github naruto naruto.txt "github version" "github edits naruto.txt"
printf '' | "$GPUSH" pull "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_ne "B9 pull rc nonzero on conflict" "0" "$RC"
if [ -e "$WORK/.git/MERGE_HEAD" ] || [ -d "$WORK/.git/rebase-merge" ] || [ -d "$WORK/.git/rebase-apply" ]; then
  bad "B9 no merge/rebase left behind"
else ok "B9 no merge/rebase left behind"; fi
assert_eq "B9 back on awdi" "awdi" "$(git -C "$WORK" symbolic-ref --short HEAD)"
assert_eq "B9 tree clean" "" "$(git -C "$WORK" status --porcelain)"
assert_contains "B9 failure reported" "$(cat "$OUTFILE")" "failed"

# B10: single remote named origin pointing at GitHub -> deduped, pushes fine
mkdir -p "$TMP/b10"
git init -q --bare -b master "$TMP/b10/gh.git"
R="$TMP/b10/repo"; git init -q -b master "$R"
commit_file "$R" a.txt "a" "a"
git -C "$R" remote add origin "$TMP/b10/gh.git"
"$GPUSH" push "$R" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B10 push rc" 0 "$RC"
assert_eq "B10 pushed" "$(sha "$R" master)" "$(sha "$TMP/b10/gh.git" refs/heads/master)"
OUT=$("$GPUSH" status "$R" 2>&1)
assert_contains "B10 one remote" "$OUT" "remotes: origin"

# B11: unknown pull spec fails cleanly
make_world b11
"$GPUSH" pull nosuchremote "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_ne "B11 unknown remote rc nonzero" "0" "$RC"

# B12: status reports behind on both remotes (github-only + intra-only)
make_world b12
teammate_commit intra  naruto i.txt i "mate intra naruto"
teammate_commit github master  g.txt g "mate github master"
OUT=$("$GPUSH" status "$WORK" 2>&1)
assert_contains "B12 status naruto behind origin" "$OUT" "origin:ahead=0 behind=1"
assert_contains "B12 status master behind github" "$OUT" "github:ahead=0 behind=1"

echo "== targeting"
make_repo() { # NAME: repo with single origin remote, pushed
  local d="$TMP/$1"
  git init -q --bare -b master "$TMP/$1-remote.git"
  git init -q -b master "$d"
  commit_file "$d" f.txt "$1" "$1 base"
  git -C "$d" remote add origin "$TMP/$1-remote.git"
  git -C "$d" push -q origin master
}
make_repo repoA; make_repo repoB; make_repo repoC
A="$TMP/repoA"; B="$TMP/repoB"; C="$TMP/repoC"
mkdir -p "$TMP/neutral" "$A/subdir"
export GPUSH_REPOS_FILE="$TMP/repos"; printf '%s\n%s\n' "$A" "$B" > "$GPUSH_REPOS_FILE"

OUT=$(cd "$A" && "$GPUSH" push 2>&1 </dev/null)
assert_contains "C1 inside A: A processed" "$OUT" "== repoA"
assert_not_contains "C1 inside A: B skipped" "$OUT" "== repoB"
OUT=$(cd "$A/subdir" && "$GPUSH" push 2>&1 </dev/null)
assert_contains "C2 inside A/subdir: A processed" "$OUT" "== repoA"
assert_not_contains "C2 inside A/subdir: B skipped" "$OUT" "== repoB"
OUT=$(cd "$TMP/neutral" && "$GPUSH" push 2>&1 </dev/null)
assert_contains "C3 neutral: A processed" "$OUT" "== repoA"
assert_contains "C3 neutral: B processed" "$OUT" "== repoB"

FAKEHOME="$TMP/fakehome"; mkdir -p "$FAKEHOME"
git init -q -b master "$FAKEHOME"; commit_file "$FAKEHOME" h.txt "h" "home"
OUT=$(cd "$FAKEHOME" && HOME="$FAKEHOME" "$GPUSH" push 2>&1 </dev/null)
assert_contains "C4 at HOME: A processed" "$OUT" "== repoA"
assert_contains "C4 at HOME: B processed" "$OUT" "== repoB"
assert_not_contains "C4 at HOME: HOME itself not targeted" "$OUT" "== fakehome"

printf 'dirtyA\n' > "$A/a.txt"; printf 'dirtyB\n' > "$B/b.txt"
BASE_B=$(sha "$B" master)
OUT=$(cd "$A" && "$GPUSH" "only A msg" 2>&1 </dev/null)
assert_contains "C5 commit msg used" "$OUT" "only A msg"
assert_eq "C5 A pushed" "$(sha "$A" master)" "$(sha "$TMP/repoA-remote.git" refs/heads/master)"
assert_eq "C5 B remote unchanged" "$BASE_B" "$(sha "$TMP/repoB-remote.git" refs/heads/master)"
if [ -n "$(git -C "$B" status --porcelain)" ]; then ok "C5 B left dirty (untouched)"; else bad "C5 B left dirty (untouched)"; fi
git -C "$B" checkout -q -- .; rm -f "$B/b.txt"

printf 'autoA\n' > "$A/auto.txt"; printf 'autoB\n' > "$B/auto.txt"
OUT=$(cd "$A" && "$GPUSH" auto --silent 2>&1 </dev/null)
assert_contains "C6 auto in A: A processed" "$OUT" "== repoA"
assert_contains "C6 auto in A: B processed" "$OUT" "== repoB"
assert_eq "C6 auto pushed B" "$(sha "$B" master)" "$(sha "$TMP/repoB-remote.git" refs/heads/master)"

OUT=$(cd "$A" && "$GPUSH" push "$B" 2>&1 </dev/null)
assert_contains "C7 explicit path wins: B processed" "$OUT" "== repoB"
assert_not_contains "C7 explicit path wins: A skipped" "$OUT" "== repoA"

OUT=$(cd "$B" && "$GPUSH" status 2>&1 </dev/null)
assert_contains "C8 status in B: B shown" "$OUT" "== $B"
assert_not_contains "C8 status in B: A not shown" "$OUT" "== $A"

OUT=$(cd "$C" && "$GPUSH" push 2>&1 </dev/null)
assert_contains "C9 untracked repo C processed" "$OUT" "== repoC"
assert_not_contains "C9 untracked repo C: A skipped" "$OUT" "== repoA"
assert_not_contains "C9 untracked repo C: B skipped" "$OUT" "== repoB"

OUT=$(cd "$A" && printf '' | "$GPUSH" pull 2>&1)
assert_contains "C10 pull in A: A processed" "$OUT" "== repoA"
assert_not_contains "C10 pull in A: B skipped" "$OUT" "== repoB"

FRESH="$TMP/fresh-repos"
GPUSH_REPOS_FILE="$FRESH" "$GPUSH" track "$A" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "C11 track creates missing repos file rc" 0 "$RC"
assert_eq "C11 repos file has A" "$A" "$(cat "$FRESH")"
OUT=$(GPUSH_REPOS_FILE="$FRESH" "$GPUSH" list 2>&1)
assert_eq "C11 list prints A" "$A" "$OUT"
GPUSH_REPOS_FILE="$FRESH" "$GPUSH" untrack "$A" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "C12 untrack rc" 0 "$RC"
assert_eq "C12 list empty after untrack" "" "$(GPUSH_REPOS_FILE="$FRESH" "$GPUSH" list 2>&1)"
GPUSH_REPOS_FILE="$FRESH" "$GPUSH" untrack "$A" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_ne "C12 untracking again is an error" "0" "$RC"
OUT=$(GPUSH_REPOS_FILE="$TMP/does-not-exist" "$GPUSH" list 2>&1); RC=$?
assert_eq "C12 list with no file rc" 0 "$RC"
assert_eq "C12 list with no file prints nothing" "" "$OUT"

echo "== install"
PFX="$TMP/prefixed"
"$ROOT/install.sh" --prefix="$PFX" --autostart </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "D1 install --prefix --autostart rc" 0 "$RC"
if [ -x "$PFX/gpush" ] && cmp -s "$ROOT/gpush" "$PFX/gpush"; then ok "D1 gpush installed to prefix"; else bad "D1 gpush installed to prefix"; fi
DESK="$HOME/.config/autostart/gpush-watcher.desktop"
assert_contains "D1 desktop entry uses custom prefix" "$(cat "$DESK" 2>/dev/null)" "Exec=/bin/bash -c \"$PFX/gpush-watcher.sh\""
"$PFX/gpush-auto.sh" --silent >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "D1 gpush-auto resolves gpush next to itself" 0 "$RC"

echo "== push policy (school/Intra vs GitHub)"
# Local commits on master, awdi (current) and other (new branch, not on any remote).
make_policy_world() {
  make_world "$1"
  OLD_MASTER=$(sha "$INTRA" refs/heads/master)
  OLD_AWDI=$(sha "$INTRA" refs/heads/awdi)
  git -C "$WORK" checkout -q master; commit_file "$WORK" m.txt m "master work"
  git -C "$WORK" checkout -q awdi;   commit_file "$WORK" a.txt a "awdi work"
  git -C "$WORK" checkout -q -b other; commit_file "$WORK" o.txt o "other work"
  git -C "$WORK" checkout -q awdi
  NEW_MASTER=$(sha "$WORK" master); NEW_AWDI=$(sha "$WORK" awdi); NEW_OTHER=$(sha "$WORK" other)
}

# E1: default (both) -> Intra gets current + default; GitHub gets everything
make_policy_world e1
"$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E1 default push rc" 0 "$RC"
assert_eq "E1 intra got master (default)" "$NEW_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E1 intra got awdi (current)" "$NEW_AWDI" "$(sha "$INTRA" refs/heads/awdi)"
assert_eq "E1 intra did NOT get other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E1 github got master" "$NEW_MASTER" "$(sha "$GH" refs/heads/master)"
assert_eq "E1 github got awdi" "$NEW_AWDI" "$(sha "$GH" refs/heads/awdi)"
assert_eq "E1 github got other" "$NEW_OTHER" "$(sha "$GH" refs/heads/other)"

# E2: current -> Intra only the current branch
make_policy_world e2
GPUSH_ORIGIN_BRANCHES=current "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E2 current push rc" 0 "$RC"
assert_eq "E2 intra got awdi (current)" "$NEW_AWDI" "$(sha "$INTRA" refs/heads/awdi)"
assert_eq "E2 intra master unchanged" "$OLD_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E2 intra no other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E2 github got master" "$NEW_MASTER" "$(sha "$GH" refs/heads/master)"
assert_eq "E2 github got other" "$NEW_OTHER" "$(sha "$GH" refs/heads/other)"

# E3: default -> Intra only master (default branch)
make_policy_world e3
GPUSH_ORIGIN_BRANCHES=default "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E3 default-only push rc" 0 "$RC"
assert_eq "E3 intra got master" "$NEW_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E3 intra awdi unchanged" "$OLD_AWDI" "$(sha "$INTRA" refs/heads/awdi)"
assert_eq "E3 intra no other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E3 github got awdi" "$NEW_AWDI" "$(sha "$GH" refs/heads/awdi)"

# E4: all -> old behavior, Intra gets everything
make_policy_world e4
GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E4 all push rc" 0 "$RC"
assert_eq "E4 intra got other" "$NEW_OTHER" "$(sha "$INTRA" refs/heads/other)"

# E5: auto mode skips repos whose only difference is a branch held back
# from Intra (no useless push attempts) but still pushes allowed branches
make_policy_world e5
GPUSH_ORIGIN_BRANCHES=current "$GPUSH" push "$WORK" >/dev/null 2>&1 </dev/null
# now only master differs locally from Intra, and policy=current -> no work
printf '%s\n' "$WORK" > "$W/repos"
OUT=$(GPUSH_REPOS_FILE="$W/repos" GPUSH_ORIGIN_BRANCHES=current "$GPUSH" auto --silent 2>&1 </dev/null)
assert_eq "E5 auto silent: no work left" "" "$OUT"

echo "== notifications"
FAKEBIN="$TMP/fakebin"; mkdir -p "$FAKEBIN"
cat > "$FAKEBIN/curl" <<'FAKE'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "$FAKE_LOG"
exit 0
FAKE
cat > "$FAKEBIN/notify-send" <<'FAKE'
#!/usr/bin/env bash
printf 'notify-send %s\n' "$*" >> "$FAKE_LOG"
exit 0
FAKE
chmod +x "$FAKEBIN/curl" "$FAKEBIN/notify-send"

FCASE="$TMP/fcases"; mkdir -p "$FCASE"
git init -q -b master "$FCASE/repo"
commit_file "$FCASE/repo" base.txt base "base"
git -C "$FCASE/repo" remote add origin "$FCASE/does-not-exist.git"
printf 'dirty\n' > "$FCASE/repo/dirty.txt"
printf '%s\n' "$FCASE/repo" > "$FCASE/repos"
FLOG="$TMP/fake.log"

# F1: failed auto-push -> Telegram + desktop popup + marker
env PATH="$FAKEBIN:$PATH" DISPLAY=:0 FAKE_LOG="$FLOG" \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_ne "F1 failed auto rc nonzero" "0" "$RC"
if [ -f "$HOME/.gpush_failed" ]; then ok "F1 failure marker written"; else bad "F1 failure marker written"; fi
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F1 telegram endpoint+token" "$L" "api.telegram.org/botfaketok/sendMessage"
assert_contains "F1 telegram chat id" "$L" "chat_id=999"
assert_contains "F1 telegram message text" "$L" "Auto-push failed for: repo"
assert_contains "F1 desktop popup" "$L" "notify-send -u critical gpush: auto-push failed"

# F2: next interactive command shows the warning from the marker
OUT=$("$GPUSH" status "$FCASE/repo" 2>&1)
assert_contains "F2 warning is shown" "$OUT" "last automatic push FAILED"
assert_contains "F2 warning names failed repo" "$OUT" "Auto-push failed for: repo"

# F3: a successful push clears the marker
git init -q --bare -b master "$FCASE/good.git"
git -C "$FCASE/repo" remote set-url origin "$FCASE/good.git"
GPUSH_REPOS_FILE="$FCASE/repos" "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F3 fixed auto rc" 0 "$RC"
if [ ! -e "$HOME/.gpush_failed" ]; then ok "F3 marker cleared after success"; else bad "F3 marker cleared after success"; fi

# F4: Telegram credentials from config file when env vars are not set
git -C "$FCASE/repo" remote set-url origin "$FCASE/does-not-exist.git"
mkdir -p "$HOME/.config/gpush"
printf 'token=filetok\nchat=filechat\n' > "$HOME/.config/gpush/telegram.conf"
chmod 600 "$HOME/.config/gpush/telegram.conf"
: > "$FLOG"
printf 'dirty2\n' > "$FCASE/repo/dirty.txt"
env -u GPUSH_TELEGRAM_TOKEN -u GPUSH_TELEGRAM_CHAT PATH="$FAKEBIN:$PATH" DISPLAY=:0 FAKE_LOG="$FLOG" \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_ne "F4 failed auto rc nonzero" "0" "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F4 config token used" "$L" "api.telegram.org/botfiletok/sendMessage"
assert_contains "F4 config chat used" "$L" "chat_id=filechat"
rm -f "$HOME/.config/gpush/telegram.conf"

# F5: no display and no telegram -> no popup/API call, marker still written
: > "$FLOG"
printf 'dirty3\n' > "$FCASE/repo/dirty.txt"
env -u DISPLAY -u WAYLAND_DISPLAY -u GPUSH_TELEGRAM_TOKEN -u GPUSH_TELEGRAM_CHAT \
    PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_ne "F5 failed auto rc nonzero" "0" "$RC"
assert_eq "F5 no popup/API without display+config" "" "$(cat "$FLOG" 2>/dev/null)"
if [ -f "$HOME/.gpush_failed" ]; then ok "F5 marker written (offline fallback)"; else bad "F5 marker written (offline fallback)"; fi

# F6: successful silent auto-push (the logout case) notifies Telegram
git init -q --bare -b master "$FCASE/good2.git"
git -C "$FCASE/repo" remote set-url origin "$FCASE/good2.git"
printf 'dirty4\n' > "$FCASE/repo/dirty.txt"
: > "$FLOG"
env -u DISPLAY -u WAYLAND_DISPLAY PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F6 successful auto rc" 0 "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F6 success telegram sent" "$L" "api.telegram.org/botfaketok/sendMessage"
assert_contains "F6 success message" "$L" "auto-push OK"
assert_contains "F6 success names repo" "$L" "Pushed: repo"
if [ ! -e "$HOME/.gpush_failed" ]; then ok "F6 marker cleared after success"; else bad "F6 marker cleared after success"; fi

# F7: GPUSH_NOTIFY_SUCCESS=0 disables the success message
printf 'dirty5\n' > "$FCASE/repo/dirty.txt"
: > "$FLOG"
env -u DISPLAY -u WAYLAND_DISPLAY PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 GPUSH_NOTIFY_SUCCESS=0 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F7 disabled-notify auto rc" 0 "$RC"
assert_eq "F7 no telegram when disabled" "" "$(cat "$FLOG" 2>/dev/null)"

echo "----"
echo "PASS=$PASS FAIL=$FAILS"
exit $(( FAILS > 0 ))
