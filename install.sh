#!/usr/bin/env bash
# Install gpush to ~/.local/bin (scripts + optional autostart watcher).
#
# Usage:
#   ./install.sh                Install gpush, gpush-auto.sh, gpush-watcher.sh
#   ./install.sh --autostart    Also install the login autostart watcher entry
#   ./install.sh --prefix DIR   Install into DIR instead of ~/.local/bin
#   ./install.sh --uninstall    Remove the installed files (keeps ~/.gpush_repos)
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
PREFIX="$HOME/.local/bin"
AUTOSTART=0
UNINSTALL=0

for arg in "$@"; do
  case "$arg" in
    --autostart) AUTOSTART=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --prefix) echo "error: --prefix needs a value, use --prefix=DIR" >&2; exit 2 ;;
    --prefix=*)
      PREFIX="${arg#--prefix=}"
      if [ -z "$PREFIX" ]; then
        echo "error: --prefix needs a non-empty directory" >&2
        exit 2
      fi
      ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

# Resolve ~ and relative prefixes to an absolute path (the autostart Exec
# needs one and must keep working regardless of the login cwd).
case "$PREFIX" in
  /*) ;;
  *)
    if [ "$PREFIX" = '~' ]; then
      PREFIX="$HOME"
    elif [ "${PREFIX:0:1}" = '~' ] && [ "${PREFIX:1:1}" = "/" ]; then
      PREFIX="$HOME/${PREFIX:2}"
    else
      PREFIX="$(pwd)/$PREFIX"
    fi
    ;;
esac

FILES=(gpush gpush-auto.sh gpush-watcher.sh)
DESKTOP="$HOME/.config/autostart/gpush-watcher.desktop"
REPOS_FILE="${GPUSH_REPOS_FILE:-$HOME/.gpush_repos}"

install_one() {
  local f="$1"
  mkdir -p "$PREFIX"
  if [ "$SRC_DIR/$f" -ef "$PREFIX/$f" ]; then
    echo "  already in place: $PREFIX/$f"
    return 0
  fi
  if [ -e "$PREFIX/$f" ] && ! cmp -s "$SRC_DIR/$f" "$PREFIX/$f"; then
    cp -a "$PREFIX/$f" "$PREFIX/$f.bak"
    echo "  backed up existing $PREFIX/$f -> $PREFIX/$f.bak"
  fi
  cp "$SRC_DIR/$f" "$PREFIX/$f"
  chmod +x "$PREFIX/$f"
  echo "  installed $PREFIX/$f"
}

# Escape a path for a quoted Exec argument in a .desktop file.
desktop_exec_path() {
  local p="$1"
  p=$(printf '%s' "$p" | sed 's/[\\"`$]/\\&/g; s/%/%%/g')
  printf '"%s"' "$p"
}

install_desktop() {
  local exec_path
  exec_path=$(desktop_exec_path "$PREFIX/gpush-watcher.sh")
  mkdir -p "$(dirname "$DESKTOP")"
  cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=GPush Auto Watcher
Exec=$exec_path
Hidden=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF
  echo "  installed autostart entry $DESKTOP"
  echo "  (takes effect at next login; start now with: nohup $PREFIX/gpush-watcher.sh >/dev/null 2>&1 &)"
}

if [ "$UNINSTALL" -eq 1 ]; then
  for f in "${FILES[@]}"; do
    if [ -e "$PREFIX/$f" ]; then rm -f "$PREFIX/$f"; echo "  removed $PREFIX/$f"; fi
  done
  if [ -e "$DESKTOP" ]; then rm -f "$DESKTOP"; echo "  removed $DESKTOP"; fi
  echo "Uninstalled. Your repos file was kept: $REPOS_FILE"
  exit 0
fi

if ! command -v git >/dev/null 2>&1; then
  echo "error: gpush needs git, but it was not found in PATH" >&2
  echo "  Install git first (e.g.: sudo apt install git, or brew install git)." >&2
  exit 1
fi

# gpush needs bash >= 4 (mapfile). macOS ships bash 3.2 - tell the user how to fix it.
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "error: gpush needs bash >= 4, but this is bash $BASH_VERSION" >&2
  if [ -n "${TERMUX_VERSION:-}" ]; then
    echo "  Termux: pkg install bash git" >&2
  elif [ "$(uname -s)" = "Darwin" ]; then
    echo "  macOS: brew install bash git  (then make sure Homebrew's bash is first in PATH)" >&2
  elif [ -n "${WSL_DISTRO_NAME:-}" ]; then
    echo "  WSL: sudo apt install bash git" >&2
  else
    echo "  Install a modern bash with your package manager, e.g.: sudo apt install bash git" >&2
  fi
  exit 1
fi

echo "Installing gpush to $PREFIX ..."
for f in "${FILES[@]}"; do install_one "$f"; done

if [ ! -f "$REPOS_FILE" ]; then
  touch "$REPOS_FILE"
  echo "  created empty repos file $REPOS_FILE (add repos with: gpush track <path>)"
fi

if [ "$AUTOSTART" -eq 1 ]; then
  install_desktop
elif [ -t 0 ]; then
  printf 'Install autostart watcher (21:00 ask + logout auto-push)? [y/N] '
  IFS= read -r ans || ans=""
  case "$ans" in y|Y|yes|YES) install_desktop ;; esac
fi

case ":$PATH:" in
  *":$PREFIX:"*) ;;
  *) printf "warning: %s is not in your PATH. Add it, e.g.: export PATH=\"%s:\$PATH\"\n" "$PREFIX" "$PREFIX" ;;
esac

echo
echo "Done. Open a new terminal (or remove any old gpush() function/alias), then:"
echo "  gpush track <path-to-repo>   # start tracking a repo"
echo "  gpush                        # auto-commit + push"
echo "  gpush \"commit message\"       # same, with your message"
