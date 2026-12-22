#!/usr/bin/env bash
# gpush test suite: targeting rules + multi-remote sync/merge + pull sources.
# Runs entirely against local bare repos in a temp dir: no network, no user
# config (HOME and global git config are redirected), no real remotes touched.
# Usage: bash tests/run-tests.sh
set -u
# Isolate from the caller's settings: GPUSH_* exported in the environment
# could change policy or even send real notifications on success paths.
while IFS= read -r v; do
  case "$v" in GPUSH_*) unset "$v" ;; esac
done < <(compgen -e)
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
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
# (WORK's remote github), branches master/feature/dev. WORK is cloned from
# intra and is on dev. make_world NAME -> sets W GH INTRA WORK BASE_FEATURE.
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
  git -C "$seed" checkout -q -b feature; commit_file "$seed" feature.txt "feature base" "feature base"
  git -C "$seed" checkout -q -b dev;   commit_file "$seed" dev.txt "dev base" "dev base"
  git -C "$seed" push -q origin --all
  git -C "$seed" push -q github --all
  git clone -q "$INTRA" "$WORK"
  git -C "$WORK" remote add github "$GH"
  git -C "$WORK" fetch -q github
  git -C "$WORK" checkout -q -b feature origin/feature
  git -C "$WORK" checkout -q -b dev origin/dev
  BASE_FEATURE=$(sha "$seed" feature)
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
teammate_commit intra  feature m.txt m "mate intra feature"
INTRA_FEATURE=$(sha "$INTRA" refs/heads/feature)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
printf '' | "$GPUSH" pull "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B1 pull rc" 0 "$RC"
assert_eq "B1 feature pulled from intra" "$INTRA_FEATURE" "$(sha "$WORK" feature)"
assert_eq "B1 master pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"
assert_eq "B1 still on dev" "dev" "$(git -C "$WORK" symbolic-ref --short HEAD)"
assert_eq "B1 tree clean" "" "$(git -C "$WORK" status --porcelain)"

# B2/B3: explicit pull source (github only / origin only)
make_world b2
teammate_commit intra  feature m.txt m "mate intra feature"
INTRA_FEATURE=$(sha "$INTRA" refs/heads/feature)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
"$GPUSH" pull github "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B2 pull github rc" 0 "$RC"
assert_eq "B2 master pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"
assert_ne "B2 feature NOT pulled from intra" "$INTRA_FEATURE" "$(sha "$WORK" feature)"
make_world b3
teammate_commit intra  feature m.txt m "mate intra feature"
INTRA_FEATURE=$(sha "$INTRA" refs/heads/feature)
teammate_commit github master  g.txt g "mate github master"
GH_MASTER=$(sha "$GH" refs/heads/master)
"$GPUSH" pull origin "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B3 pull origin rc" 0 "$RC"
assert_eq "B3 feature pulled from intra" "$INTRA_FEATURE" "$(sha "$WORK" feature)"
assert_ne "B3 master NOT pulled from github" "$GH_MASTER" "$(sha "$WORK" master)"

# B4: with the all-branches policy, push sends a NON-current branch to BOTH remotes
make_world b4
git -C "$WORK" checkout -q feature; commit_file "$WORK" local.txt "l" "local feature"; git -C "$WORK" checkout -q dev
LP=$(sha "$WORK" feature)
GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B4 push rc" 0 "$RC"
assert_eq "B4 feature on intra" "$LP" "$(sha "$INTRA" refs/heads/feature)"
assert_eq "B4 feature on github" "$LP" "$(sha "$GH" refs/heads/feature)"

# B5: branch behind GITHUB-only: one prompt, syncs, pushes to both
make_world b5
teammate_commit github feature g.txt g "mate github only"
GH_TIP=$(sha "$GH" refs/heads/feature)
printf 'y\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B5 push rc" 0 "$RC"
assert_eq "B5 intra synced to github tip" "$GH_TIP" "$(sha "$INTRA" refs/heads/feature)"
assert_eq "B5 github unchanged" "$GH_TIP" "$(sha "$GH" refs/heads/feature)"

# B6: remotes diverged from each other + local ahead: one prompt, merge,
# both remotes converge on the same tip, all commits preserved
make_world b6
teammate_commit intra  feature i.txt i "mate intra side"
teammate_commit github feature g.txt g "mate github side"
git -C "$WORK" checkout -q feature; commit_file "$WORK" local.txt "l" "my local side"; git -C "$WORK" checkout -q dev
printf 'y\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_eq "B6 push rc" 0 "$RC"
assert_eq "B6 intra==github feature" "$(sha "$INTRA" refs/heads/feature)" "$(sha "$GH" refs/heads/feature)"
assert_eq "B6 local==intra feature" "$(sha "$WORK" feature)" "$(sha "$INTRA" refs/heads/feature)"
LOG=$(git -C "$WORK" log --format=%s feature 2>/dev/null)
assert_contains "B6 has local side" "$LOG" "my local side"
assert_contains "B6 has intra side" "$LOG" "mate intra side"
assert_contains "B6 has github side" "$LOG" "mate github side"
assert_eq "B6 back on dev" "dev" "$(git -C "$WORK" symbolic-ref --short HEAD)"

# B7: declining the sync skips pushing the stale branch, rc nonzero, remotes untouched
make_world b7
teammate_commit intra feature m.txt m "mate feature"
INTRA_FEATURE=$(sha "$INTRA" refs/heads/feature)
git -C "$WORK" checkout -q feature; commit_file "$WORK" local.txt "l" "local feature"; git -C "$WORK" checkout -q dev
printf 'n\n' | GPUSH_ORIGIN_BRANCHES=all "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_ne "B7 push rc nonzero" "0" "$RC"
assert_eq "B7 github feature unchanged" "$BASE_FEATURE" "$(sha "$GH" refs/heads/feature)"
assert_eq "B7 intra feature unchanged" "$INTRA_FEATURE" "$(sha "$INTRA" refs/heads/feature)"

# B8: silent auto mode syncs diverged branches without prompting
make_world b8
teammate_commit intra feature m.txt m "mate feature"
git -C "$WORK" checkout -q feature; commit_file "$WORK" local.txt "l" "local feature work"; git -C "$WORK" checkout -q dev
printf '%s\n' "$WORK" > "$W/repos"
GPUSH_REPOS_FILE="$W/repos" GPUSH_ORIGIN_BRANCHES=all "$GPUSH" auto --silent >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "B8 auto rc" 0 "$RC"
assert_eq "B8 intra==github feature" "$(sha "$INTRA" refs/heads/feature)" "$(sha "$GH" refs/heads/feature)"
LOG=$(git -C "$WORK" log --format=%s feature 2>/dev/null)
assert_contains "B8 local work kept" "$LOG" "local feature work"
assert_contains "B8 mate work kept" "$LOG" "mate feature"

# B9: conflicting remote edits abort cleanly, leave no merge/rebase state
make_world b9
teammate_commit intra  feature feature.txt "intra version"  "intra edits feature.txt"
teammate_commit github feature feature.txt "github version" "github edits feature.txt"
printf '' | "$GPUSH" pull "$WORK" >"$OUTFILE" 2>&1; RC=$?
assert_ne "B9 pull rc nonzero on conflict" "0" "$RC"
if [ -e "$WORK/.git/MERGE_HEAD" ] || [ -d "$WORK/.git/rebase-merge" ] || [ -d "$WORK/.git/rebase-apply" ]; then
  bad "B9 no merge/rebase left behind"
else ok "B9 no merge/rebase left behind"; fi
assert_eq "B9 back on dev" "dev" "$(git -C "$WORK" symbolic-ref --short HEAD)"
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
teammate_commit intra  feature i.txt i "mate intra feature"
teammate_commit github master  g.txt g "mate github master"
OUT=$("$GPUSH" status "$WORK" 2>&1)
assert_contains "B12 status feature behind origin" "$OUT" "origin:ahead=0 behind=1"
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

echo "== repo file robustness"
# R1: missing repos file fails loudly on every action command and does NOT
# clear the previous failure marker.
MISSING_REPOS="$TMP/definitely-missing-repos"
BROKEN_MARKER="$HOME/.gpush_failed"
check_missing_repos() { # label args...
  local label="$1"; shift
  local out rc
  printf 'previous failure\n' > "$BROKEN_MARKER"
  out=$(cd "$TMP/neutral" && GPUSH_REPOS_FILE="$MISSING_REPOS" "$GPUSH" "$@" </dev/null 2>&1); rc=$?
  assert_ne "$label rc nonzero" "0" "$rc"
  assert_contains "$label says no repos file" "$out" "no repos file"
  assert_eq "$label marker preserved" "previous failure" "$(cat "$BROKEN_MARKER" 2>/dev/null)"
}
check_missing_repos "R1 plain gpush missing repos file"
check_missing_repos "R1 push missing repos file" push
check_missing_repos "R1 pull missing repos file" pull
check_missing_repos "R1 status missing repos file" status
check_missing_repos "R1 auto missing repos file" auto --silent

# R2: repos file exists but all tracked dirs are gone -> nonzero, marker kept
GONE="$TMP/gone-repo"
mkdir -p "$GONE"; git init -q -b master "$GONE"; rm -rf "$GONE"
printf '%s\n' "$GONE" > "$TMP/gone-repos"
printf 'previous failure\n' > "$BROKEN_MARKER"
OUT=$(cd "$TMP/neutral" && GPUSH_REPOS_FILE="$TMP/gone-repos" "$GPUSH" push </dev/null 2>&1); RC=$?
assert_ne "R2 vanished tracked repo rc nonzero" "0" "$RC"
assert_contains "R2 vanished tracked repo reported" "$OUT" "no tracked repositories"
assert_eq "R2 vanished tracked repo marker preserved" "previous failure" "$(cat "$BROKEN_MARKER" 2>/dev/null)"
rm -f "$BROKEN_MARKER"

# R3: relative entries in the repos file are rejected with a warning instead
# of silently breaking after the first repo cd.
printf 'repoA\n%s\n' "$A" > "$TMP/rel-repos"
OUT=$(GPUSH_REPOS_FILE="$TMP/rel-repos" "$GPUSH" list 2>"$TMP/rel.err"); RC=$?
assert_eq "R3 list with relative entry rc" 0 "$RC"
assert_eq "R3 only absolute entry listed" "$A" "$OUT"
assert_contains "R3 warns about relative entry" "$(cat "$TMP/rel.err")" "ignoring non-absolute path"

# R4: track reports write failure instead of claiming success
RO_REPOS="$TMP/ro-repos"
printf '%s\n' "$A" > "$RO_REPOS"; chmod 444 "$RO_REPOS"
OUT=$(GPUSH_REPOS_FILE="$RO_REPOS" "$GPUSH" track "$B" 2>&1); RC=$?
assert_ne "R4 track unwritable file rc nonzero" "0" "$RC"
assert_contains "R4 track reports write failure" "$OUT" "cannot write"
assert_not_contains "R4 track does not claim success" "$OUT" "tracking:"
assert_eq "R4 file unchanged" "$A" "$(cat "$RO_REPOS")"

# R5: untrack preserves the repos file mode and missing file is an error
MODE_REPOS="$TMP/mode-repos"
printf '%s\n%s\n' "$A" "$B" > "$MODE_REPOS"; chmod 640 "$MODE_REPOS"
OUT=$(GPUSH_REPOS_FILE="$MODE_REPOS" "$GPUSH" untrack "$A" 2>&1); RC=$?
assert_eq "R5 untrack rc" 0 "$RC"
assert_eq "R5 remaining entry kept" "$B" "$(cat "$MODE_REPOS")"
assert_eq "R5 mode preserved" "640" "$(stat -c %a "$MODE_REPOS" 2>/dev/null)"
OUT=$(GPUSH_REPOS_FILE="$TMP/no-such-untrack" "$GPUSH" untrack "$A" 2>&1); RC=$?
assert_ne "R5 untrack missing repos file rc nonzero" "0" "$RC"
assert_contains "R5 untrack missing file message" "$OUT" "no repos file"

echo "== install"
PFX="$TMP/prefixed"
"$ROOT/install.sh" --prefix="$PFX" --autostart </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "D1 install --prefix --autostart rc" 0 "$RC"
if [ -x "$PFX/gpush" ] && cmp -s "$ROOT/gpush" "$PFX/gpush"; then ok "D1 gpush installed to prefix"; else bad "D1 gpush installed to prefix"; fi
DESK="$HOME/.config/autostart/gpush-watcher.desktop"
assert_contains "D1 desktop entry uses custom prefix" "$(cat "$DESK" 2>/dev/null)" "Exec=\"$PFX/gpush-watcher.sh\""
assert_not_contains "D1 desktop entry has no hardcoded bash path" "$(cat "$DESK" 2>/dev/null)" "/bin/bash"
assert_contains "D1 PATH warning names custom prefix" "$(cat "$OUTFILE")" "$PFX is not in your PATH"
assert_not_contains "D1 PATH warning not default prefix" "$(cat "$OUTFILE")" "$HOME/.local/bin is not in your PATH"
"$PFX/gpush-auto.sh" --silent >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "D1 gpush-auto resolves gpush next to itself" 0 "$RC"

# D2: empty --prefix is rejected before creating anything
"$ROOT/install.sh" --prefix= </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "D2 empty --prefix rejected rc" 2 "$RC"
assert_contains "D2 empty --prefix explained" "$(cat "$OUTFILE")" "non-empty directory"

# D3: relative prefix is normalized to an absolute path in the desktop entry
RELDIR="$TMP/relprefix"
mkdir -p "$RELDIR"
(cd "$RELDIR" && "$ROOT/install.sh" --prefix=bin --autostart </dev/null >"$OUTFILE" 2>&1); RC=$?
assert_eq "D3 relative prefix install rc" 0 "$RC"
assert_contains "D3 desktop entry absolute" "$(cat "$DESK" 2>/dev/null)" "Exec=\"$RELDIR/bin/gpush-watcher.sh\""

# D4: a prefix with spaces is quoted correctly in the desktop entry
SPACEPFX="$TMP/prefix with space"
"$ROOT/install.sh" --prefix="$SPACEPFX" --autostart </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "D4 space prefix install rc" 0 "$RC"
assert_contains "D4 desktop entry quotes spaced path" "$(cat "$DESK" 2>/dev/null)" "Exec=\"$SPACEPFX/gpush-watcher.sh\""

# D5: get-gpush download mode cleans its temp dir (no exec skipping EXIT trap)
DL="$TMP/dl"; mkdir -p "$DL" "$TMP/leakdir"
cp "$ROOT/get-gpush.sh" "$DL/get-gpush.sh"; chmod +x "$DL/get-gpush.sh"
DLBIN="$TMP/dlbin"; mkdir -p "$DLBIN"
cat > "$DLBIN/curl" <<'FAKE'
#!/usr/bin/env bash
out=""; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
f="${url##*/}"
[ -n "$out" ] && cp "$FAKE_SRC/$f" "$out"
FAKE
chmod +x "$DLBIN/curl"
DLHOME="$TMP/dlhome"; mkdir -p "$DLHOME"
TMPDIR="$TMP/leakdir" PATH="$DLBIN:$PATH" FAKE_SRC="$ROOT" HOME="$DLHOME" \
  GPUSH_REPOS_FILE="$TMP/dlrepos" bash "$DL/get-gpush.sh" --prefix="$TMP/dlprefix" \
  >"$OUTFILE" 2>&1; RC=$?
assert_eq "D5 get-gpush download install rc" 0 "$RC"
if [ -x "$TMP/dlprefix/gpush" ]; then ok "D5 get-gpush installed gpush"; else bad "D5 get-gpush installed gpush"; fi
assert_eq "D5 get-gpush removed temp dir" "" "$(ls -A "$TMP/leakdir" 2>/dev/null)"

echo "== push policy (school/Intra vs GitHub)"
# Local commits on master, dev (current) and other (new branch, not on any remote).
make_policy_world() {
  make_world "$1"
  OLD_MASTER=$(sha "$INTRA" refs/heads/master)
  OLD_DEV=$(sha "$INTRA" refs/heads/dev)
  git -C "$WORK" checkout -q master; commit_file "$WORK" m.txt m "master work"
  git -C "$WORK" checkout -q dev;   commit_file "$WORK" a.txt a "dev work"
  git -C "$WORK" checkout -q -b other; commit_file "$WORK" o.txt o "other work"
  git -C "$WORK" checkout -q dev
  NEW_MASTER=$(sha "$WORK" master); NEW_DEV=$(sha "$WORK" dev); NEW_OTHER=$(sha "$WORK" other)
}

# E1: default (both) -> Intra gets current + default; GitHub gets everything
make_policy_world e1
"$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E1 default push rc" 0 "$RC"
assert_eq "E1 intra got master (default)" "$NEW_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E1 intra got dev (current)" "$NEW_DEV" "$(sha "$INTRA" refs/heads/dev)"
assert_eq "E1 intra did NOT get other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E1 github got master" "$NEW_MASTER" "$(sha "$GH" refs/heads/master)"
assert_eq "E1 github got dev" "$NEW_DEV" "$(sha "$GH" refs/heads/dev)"
assert_eq "E1 github got other" "$NEW_OTHER" "$(sha "$GH" refs/heads/other)"

# E2: current -> Intra only the current branch
make_policy_world e2
GPUSH_ORIGIN_BRANCHES=current "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E2 current push rc" 0 "$RC"
assert_eq "E2 intra got dev (current)" "$NEW_DEV" "$(sha "$INTRA" refs/heads/dev)"
assert_eq "E2 intra master unchanged" "$OLD_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E2 intra no other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E2 github got master" "$NEW_MASTER" "$(sha "$GH" refs/heads/master)"
assert_eq "E2 github got other" "$NEW_OTHER" "$(sha "$GH" refs/heads/other)"

# E3: default -> Intra only master (default branch)
make_policy_world e3
GPUSH_ORIGIN_BRANCHES=default "$GPUSH" push "$WORK" >"$OUTFILE" 2>&1 </dev/null; RC=$?
assert_eq "E3 default-only push rc" 0 "$RC"
assert_eq "E3 intra got master" "$NEW_MASTER" "$(sha "$INTRA" refs/heads/master)"
assert_eq "E3 intra dev unchanged" "$OLD_DEV" "$(sha "$INTRA" refs/heads/dev)"
assert_eq "E3 intra no other" "" "$(sha "$INTRA" refs/heads/other)"
assert_eq "E3 github got dev" "$NEW_DEV" "$(sha "$GH" refs/heads/dev)"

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
cfg=""
case " $* " in
  *" --config - "*|*" -K - "*) cfg=$(cat) ;;
esac
printf 'ARGV %s\n' "$*" >> "$FAKE_LOG"
[ -n "$cfg" ] && printf 'CFG %s\n' "$cfg" >> "$FAKE_LOG"
all="$* $cfg"
case "$all" in
  *getUpdates*)
    if [ "${FAKE_NO_CHAT:-}" = 1 ]; then
      printf '%s\n' '{"ok":true,"result":[]}'
    else
      printf '%s\n' '{"ok":true,"result":[{"message":{"chat":{"id":-1001234,"type":"private"}}}]}'
    fi ;;
  *getMe*)
    printf '%s\n' '{"ok":true,"result":{"username":"gpush_test_bot"}}' ;;
  *sendMessage*)
    [ "${FAKE_SEND_FAIL:-}" = 1 ] && exit 22 ;;
esac
exit 0
FAKE
cat > "$FAKEBIN/notify-send" <<'FAKE'
#!/usr/bin/env bash
printf 'notify-send %s\n' "$*" >> "$FAKE_LOG"
exit 0
FAKE
cat > "$FAKEBIN/zenity" <<'FAKE'
#!/usr/bin/env bash
printf 'zenity %s\n' "$*" >> "$FAKE_LOG"
exit 1
FAKE
chmod +x "$FAKEBIN/curl" "$FAKEBIN/notify-send" "$FAKEBIN/zenity"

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
assert_contains "F1 desktop popup" "$L" "notify-send -u normal -t 8000 -r 4242 gpush: auto-push failed"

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

# F8: success does NOT pop a desktop notification by default (failure only)
printf 'dirty6\n' > "$FCASE/repo/dirty.txt"
: > "$FLOG"
env DISPLAY=:0 PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F8 success rc" 0 "$RC"
assert_not_contains "F8 no success popup by default" "$(cat "$FLOG" 2>/dev/null)" "notify-send"

# F9: GPUSH_NOTIFY_DESKTOP=all enables the success popup too
printf 'dirty7\n' > "$FCASE/repo/dirty.txt"
: > "$FLOG"
env DISPLAY=:0 PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" GPUSH_NOTIFY_DESKTOP=all \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F9 success rc" 0 "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F9 success popup" "$L" "notify-send -u low -t 8000 -r 4242 gpush: auto-push done"

# F10: GPUSH_NOTIFY_DESKTOP=0 silences even failure popups (Telegram remains)
git -C "$FCASE/repo" remote set-url origin "$FCASE/does-not-exist.git"
printf 'dirty8\n' > "$FCASE/repo/dirty.txt"
: > "$FLOG"
env DISPLAY=:0 PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" GPUSH_NOTIFY_DESKTOP=0 \
    GPUSH_TELEGRAM_TOKEN=faketok GPUSH_TELEGRAM_CHAT=999 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --silent </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_ne "F10 failed auto rc nonzero" "0" "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_not_contains "F10 no failure popup when disabled" "$L" "notify-send"
assert_contains "F10 telegram still sent" "$L" "auto-push FAILED"

# F11: ask dialog title follows GPUSH_ASK_TIME (custom, then invalid -> 21:00)
printf 'dirty9\n' > "$FCASE/repo/dirty9.txt"
: > "$FLOG"
env DISPLAY=:0 PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" GPUSH_ASK_TIME=07:05 \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --ask </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F11 auto ask decline rc" 0 "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F11 custom ask time title" "$L" "--title=7:05 AM Git Push"
assert_contains "F11 dialog lists repo" "$L" "repo"
: > "$FLOG"
env DISPLAY=:0 PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" GPUSH_ASK_TIME=not-a-time \
    GPUSH_REPOS_FILE="$FCASE/repos" \
    "$GPUSH" auto --ask </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "F12 auto ask invalid time rc" 0 "$RC"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "F12 invalid ask time falls back" "$L" "--title=9:00 PM Git Push"

echo "== telegram setup"
TCFG="$TMP/telegram.conf"
# G1: flags save the config (mode 600), verify the token and send a test
: > "$FLOG"
GPUSH_TELEGRAM_CONFIG="$TCFG" PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token flagtok --chat 12345 >"$OUTFILE" 2>&1; RC=$?
assert_eq "G1 setup rc" 0 "$RC"
assert_contains "G1 token saved" "$(cat "$TCFG" 2>/dev/null)" "token=flagtok"
assert_contains "G1 chat saved" "$(cat "$TCFG" 2>/dev/null)" "chat=12345"
assert_eq "G1 config mode 600" "600" "$(stat -c %a "$TCFG" 2>/dev/null)"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "G1 token verified" "$L" "api.telegram.org/botflagtok/getMe"
assert_contains "G1 test message sent" "$L" "api.telegram.org/botflagtok/sendMessage"
assert_contains "G1 test message chat" "$L" "chat_id=12345"

# G2: --show reports the config but never prints the token
OUT=$(GPUSH_TELEGRAM_CONFIG="$TCFG" "$GPUSH" telegram --show 2>&1)
assert_contains "G2 show config path" "$OUT" "$TCFG"
assert_contains "G2 show mode" "$OUT" "600"
assert_contains "G2 show chat" "$OUT" "12345"
assert_contains "G2 show masks token" "$OUT" "token:       ***"
assert_not_contains "G2 show hides token" "$OUT" "flagtok"

# G3: chat id auto-detected from getUpdates when --chat is omitted
: > "$FLOG"
GPUSH_TELEGRAM_CONFIG="$TMP/telegram2.conf" PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token detecttok </dev/null >"$OUTFILE" 2>&1; RC=$?
assert_eq "G3 detect rc" 0 "$RC"
assert_contains "G3 detected chat saved" "$(cat "$TMP/telegram2.conf" 2>/dev/null)" "chat=-1001234"
L=$(cat "$FLOG" 2>/dev/null)
assert_contains "G3 asked getUpdates" "$L" "api.telegram.org/botdetecttok/getUpdates"

# G4: --no-test saves without sending a message
: > "$FLOG"
GPUSH_TELEGRAM_CONFIG="$TMP/telegram3.conf" PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token quiettok --chat 7 --no-test >"$OUTFILE" 2>&1; RC=$?
assert_eq "G4 no-test rc" 0 "$RC"
assert_contains "G4 saved" "$(cat "$TMP/telegram3.conf" 2>/dev/null)" "token=quiettok"
assert_not_contains "G4 no message sent" "$(cat "$FLOG" 2>/dev/null)" "sendMessage"

# G5: no token and no terminal -> clear error, nothing written
OUT=$(GPUSH_TELEGRAM_CONFIG="$TMP/telegram4.conf" "$GPUSH" telegram </dev/null 2>&1); RC=$?
assert_ne "G5 no token rc nonzero" "0" "$RC"
assert_contains "G5 hints --token" "$OUT" "--token"
if [ ! -e "$TMP/telegram4.conf" ]; then ok "G5 no config written"; else bad "G5 no config written"; fi

# G6: token can be piped on stdin (prompt path, non-terminal)
: > "$FLOG"
printf 'pipedtok\n' | GPUSH_TELEGRAM_CONFIG="$TMP/telegram5.conf" PATH="$FAKEBIN:$PATH" \
  FAKE_LOG="$FLOG" "$GPUSH" telegram --chat 55 --no-test >"$OUTFILE" 2>&1; RC=$?
assert_eq "G6 piped token rc" 0 "$RC"
assert_contains "G6 piped token saved" "$(cat "$TMP/telegram5.conf" 2>/dev/null)" "token=pipedtok"
assert_contains "G6 piped chat saved" "$(cat "$TMP/telegram5.conf" 2>/dev/null)" "chat=55"

# H1: the bot token travels on stdin (curl config), never in argv/ps
assert_contains "H1 URL came via stdin config" "$(grep '^CFG' "$FLOG" 2>/dev/null)" "api.telegram.org"
assert_not_contains "H1 token not in argv" "$(grep '^ARGV' "$FLOG" 2>/dev/null)" "pipedtok"

# H2: detection retries, then falls back to a pasted chat id
: > "$FLOG"
printf '\n\n\n12345\n' | GPUSH_TELEGRAM_CONFIG="$TMP/telegram6.conf" FAKE_NO_CHAT=1 \
  PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token nochattok --no-test >"$OUTFILE" 2>&1; RC=$?
assert_eq "H2 retry rc" 0 "$RC"
assert_contains "H2 pasted chat saved" "$(cat "$TMP/telegram6.conf" 2>/dev/null)" "chat=12345"
assert_eq "H2 tried detection 3 times" 3 "$(grep -c 'getUpdates' "$FLOG" 2>/dev/null)"

# H3: an invalid chat id gets a friendly retry, then a clear error
OUT=$(printf 'nope\n' | GPUSH_TELEGRAM_CONFIG="$TMP/telegram7.conf" \
  PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token tok --chat nope 2>&1); RC=$?
assert_ne "H3 invalid chat rc nonzero" "0" "$RC"
assert_contains "H3 friendly error" "$OUT" "no valid chat id"
if [ ! -e "$TMP/telegram7.conf" ]; then ok "H3 no config written"; else bad "H3 no config written"; fi

# H4: a config readable by others triggers a chmod warning
printf 'token=modetok\nchat=1\n' > "$TMP/telegram8.conf"; chmod 644 "$TMP/telegram8.conf"
OUT=$(GPUSH_TELEGRAM_CONFIG="$TMP/telegram8.conf" "$GPUSH" telegram --show 2>&1)
assert_contains "H4 warns about permissions" "$OUT" "chmod 600"
assert_contains "H4 still shows chat" "$OUT" "chat:        1"

# G7: missing option values fail fast (previously looped forever)
run_timeout() { # secs command...
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"; else "$@"; fi
}
OUT=$(run_timeout 3 "$GPUSH" telegram --token </dev/null 2>&1); RC=$?
assert_eq "G7 --token without value rc" 2 "$RC"
assert_contains "G7 --token without value message" "$OUT" "--token needs a value"
OUT=$(run_timeout 3 "$GPUSH" telegram --chat </dev/null 2>&1); RC=$?
assert_eq "G7 --chat without value rc" 2 "$RC"
assert_contains "G7 --chat without value message" "$OUT" "--chat needs a value"
OUT=$(run_timeout 3 "$GPUSH" telegram --token= </dev/null 2>&1); RC=$?
assert_eq "G7 --token= empty rc" 2 "$RC"
assert_contains "G7 --token= empty message" "$OUT" "--token needs a value"

# G8: custom config parent directory is NOT chmodded to 700
CUSTOM_PARENT="$TMP/customcfg"; mkdir -p "$CUSTOM_PARENT"; chmod 755 "$CUSTOM_PARENT"
GPUSH_TELEGRAM_CONFIG="$CUSTOM_PARENT/telegram.conf" PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token customtok --chat 5 --no-test >"$OUTFILE" 2>&1; RC=$?
assert_eq "G8 custom config parent install rc" 0 "$RC"
assert_eq "G8 custom config file mode 600" "600" "$(stat -c %a "$CUSTOM_PARENT/telegram.conf" 2>/dev/null)"
assert_eq "G8 custom parent mode preserved" "755" "$(stat -c %a "$CUSTOM_PARENT" 2>/dev/null)"

# G9: if the test message fails, the saved config is mentioned and kept
: > "$FLOG"
OUT=$(GPUSH_TELEGRAM_CONFIG="$TMP/telegram-fail.conf" PATH="$FAKEBIN:$PATH" \
  FAKE_LOG="$FLOG" FAKE_SEND_FAIL=1 \
  "$GPUSH" telegram --token failtok --chat 6 2>&1); RC=$?
assert_ne "G9 failed test message rc nonzero" "0" "$RC"
assert_contains "G9 notes config was saved" "$OUT" "config was saved"
if [ -f "$TMP/telegram-fail.conf" ]; then ok "G9 config kept after failed test"; else bad "G9 config kept after failed test"; fi

# H5: chat ids must be optional '-' + digits only
OUT=$(printf '\n' | GPUSH_TELEGRAM_CONFIG="$TMP/telegram-badchat.conf" \
  PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token tok --chat 1-2 --no-test 2>&1); RC=$?
assert_ne "H5 hyphenated chat id rejected" "0" "$RC"
assert_contains "H5 invalid chat error" "$OUT" "no valid chat id"
OUT=$(printf '\n' | GPUSH_TELEGRAM_CONFIG="$TMP/telegram-badchat2.conf" \
  PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
  "$GPUSH" telegram --token tok --chat -- --no-test 2>&1); RC=$?
assert_ne "H5 double-dash chat id rejected" "0" "$RC"
if [ ! -e "$TMP/telegram-badchat.conf" ] && [ ! -e "$TMP/telegram-badchat2.conf" ]; then
  ok "H5 invalid chat ids not saved"
else
  bad "H5 invalid chat ids not saved"
fi

echo "== watcher"
# W1: invalid GPUSH_ASK_TIME warns and falls back instead of killing watcher
RUN_DIR="$TMP/xdg-runtime"; mkdir -p "$RUN_DIR"; chmod 700 "$RUN_DIR"
: > "$HOME/.gpush.log"
env HOME="$HOME" XDG_RUNTIME_DIR="$RUN_DIR" GPUSH_REPOS_FILE="$TMP/no-repos-at-all" \
    GPUSH_ASK_TIME="not-a-time" PATH="$FAKEBIN:$PATH" FAKE_LOG="$FLOG" \
    "$ROOT/gpush-watcher.sh" >/dev/null 2>&1 &
WPID=$!
sleep 0.5
WALIVE=0
if kill -0 "$WPID" 2>/dev/null; then WALIVE=1; fi
kill -TERM "$WPID" 2>/dev/null || true
wait "$WPID" 2>/dev/null || true
assert_eq "W1 watcher stayed alive on invalid time" 1 "$WALIVE"
assert_contains "W1 warns about invalid GPUSH_ASK_TIME" "$(cat "$HOME/.gpush.log" 2>/dev/null)" "invalid GPUSH_ASK_TIME"
assert_contains "W1 fallback time logged" "$(cat "$HOME/.gpush.log" 2>/dev/null)" "using 21:00"
if [ -f "$RUN_DIR/gpush-watcher-$(id -u).lock" ]; then
  ok "W1 lock file lives in XDG_RUNTIME_DIR"
else
  bad "W1 lock file lives in XDG_RUNTIME_DIR"
fi

echo "----"
echo "PASS=$PASS FAIL=$FAILS"
exit $(( FAILS > 0 ))
