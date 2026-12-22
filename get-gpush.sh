#!/usr/bin/env bash
# get-gpush.sh - install gpush with one script/command, on any platform.
#
#   curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/vmbral/gpush/main/get-gpush.sh | bash -s -- --autostart
#
# Downloads the latest gpush from GitHub into a temp dir and runs install.sh
# from there. Inside a cloned repo it uses the local files instead.
# Options are passed through to install.sh: --autostart, --prefix=DIR, --uninstall.
set -eo pipefail

REF="${GPUSH_REF:-main}"
BASE_URL="https://raw.githubusercontent.com/vmbral/gpush/$REF"

if [ -z "${BASH_VERSION:-}" ]; then
  echo "error: run this with bash, e.g.: curl -fsSL <url> | bash" >&2
  exit 1
fi

# gpush needs bash >= 4 (stock macOS bash 3.2 is too old) - say how to fix it here,
# before handing off to install.sh.
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "error: gpush needs bash >= 4, but this is bash $BASH_VERSION" >&2
  if [ -n "${TERMUX_VERSION:-}" ]; then
    echo "  Termux: pkg install bash git" >&2
  elif [ "$(uname -s)" = "Darwin" ]; then
    echo "  macOS: brew install bash git  (then re-run; Homebrew bash must come first in PATH)" >&2
  else
    echo "  Install a modern bash with your package manager, e.g.: sudo apt install bash git" >&2
  fi
  exit 1
fi

if ! command -v git >/dev/null 2>&1; then
  echo "error: gpush needs git, but it was not found in PATH." >&2
  echo "  Install git first (e.g.: sudo apt install git, or pkg install git on Termux)." >&2
  exit 1
fi

# Termux: default install prefix is $PREFIX/bin unless --prefix= was given.
maybe_add_termux_prefix() {
  if [ -n "${TERMUX_VERSION:-}" ]; then
    local a
    for a in "$@"; do case "$a" in --prefix*) return;; esac; done
    set -- --prefix="${PREFIX:-/data/data/com.termux/files/usr}/bin" "$@"
  fi
  printf '%s\n' "$@"
}

run_installer() {
  local dir="$1"; shift
  local args=()
  while IFS= read -r a; do [ -n "$a" ] && args+=("$a"); done < <(maybe_add_termux_prefix "$@")
  bash "$dir/install.sh" "${args[@]}"
}

# Local mode: running inside a clone that has the files.
SCRIPT_DIR=""
if SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"; then
  :
else
  SCRIPT_DIR=""
fi
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/install.sh" ] && [ -f "$SCRIPT_DIR/gpush" ]; then
  run_installer "$SCRIPT_DIR" "$@" || exit $?
  exit 0
fi

# Download mode: fetch the scripts, sanity-check them, then install.
# EXIT trap cleans TMP_DIR when run_installer returns (no exec, which would
# replace the shell and skip the trap).
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
for f in gpush gpush-auto.sh gpush-watcher.sh install.sh; do
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$BASE_URL/$f" -o "$TMP_DIR/$f"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$TMP_DIR/$f" "$BASE_URL/$f"
  else
    echo "error: need curl or wget to download gpush. Install one, or use:" >&2
    echo "  git clone https://github.com/vmbral/gpush.git && cd gpush && ./install.sh" >&2
    exit 1
  fi
  chmod +x "$TMP_DIR/$f"
  bash -n "$TMP_DIR/$f" || { echo "error: downloaded $f failed syntax check, aborting" >&2; exit 1; }
done
run_installer "$TMP_DIR" "$@"
