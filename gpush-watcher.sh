#!/usr/bin/env bash
# gpush watcher: asks once a day at/after GPUSH_ASK_TIME (default 21:00) with
# zenity, and auto-pushes silently when the session ends (logout / DBus
# disconnect). Delegates to gpush via gpush-auto.sh next to this script.

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
AUTO="$SELF_DIR/gpush-auto.sh"
[ -x "$AUTO" ] || AUTO="$HOME/.local/bin/gpush-auto.sh"

LOGFILE="$HOME/.gpush.log"
umask 077
LOCK_DIR="${XDG_RUNTIME_DIR:-/tmp}"
if [ ! -d "$LOCK_DIR" ] || [ ! -w "$LOCK_DIR" ]; then LOCK_DIR="/tmp"; fi
LOCKFILE="$LOCK_DIR/gpush-watcher-$(id -u).lock"
exec 9>>"$LOCKFILE"
flock -n 9 || exit 0

export GIT_TERMINAL_PROMPT=0
PUSHED=0
DBUS_WATCH_PID=""
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Watcher started (PID $$)" >> "$LOGFILE"

on_logout() {
  trap '' TERM HUP INT
  [ "$PUSHED" -eq 1 ] && exit 0
  PUSHED=1
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] Logout detected, running auto-push..." >> "$LOGFILE"
  # Kill the DBus watcher (its trap kills dbus-monitor) plus any other direct
  # children such as the sleep below -- pkill -P alone only reaches direct
  # children, leaving the dbus-monitor grandchild orphaned.
  if [ -n "$DBUS_WATCH_PID" ]; then
    pkill -P "$DBUS_WATCH_PID" 2>/dev/null
    kill -TERM "$DBUS_WATCH_PID" 2>/dev/null
  fi
  pkill -P $$ 2>/dev/null
  "$AUTO" --silent >> "$LOGFILE" 2>&1
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] Auto-push finished (exit $?)" >> "$LOGFILE"
  exit 0
}
trap on_logout TERM HUP INT EXIT

if [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-monitor >/dev/null 2>&1; then
  (
    mon=""
    trap 'if [ -n "$mon" ]; then kill "$mon" 2>/dev/null; fi; exit 0' TERM INT HUP
    dbus-monitor --session "type='signal',interface='org.freedesktop.DBus',member='Disconnected'" >/dev/null 2>&1 &
    mon=$!
    wait "$mon" 2>/dev/null
    kill -TERM $$ 2>/dev/null
  ) 9>&- &
  DBUS_WATCH_PID=$!
fi

# Parse HH:MM (00:00-23:59) to minutes since midnight; nonzero on bad input.
ask_time_minutes() {
  local t="${1:-}" h m
  case "$t" in
    [0-1][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) ;;
    *) return 1 ;;
  esac
  h="${t%%:*}"; m="${t##*:}"
  h="${h#0}"; m="${m#0}"
  printf '%s\n' "$((h * 60 + m))"
}

# Trigger once per day when the clock is at/after ASK_TIME -- not only on the
# exact minute, so a laptop asleep during that minute still asks on resume.
ASK_TIME="${GPUSH_ASK_TIME:-21:00}"
if ! ASK_MIN=$(ask_time_minutes "$ASK_TIME"); then
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] warning: invalid GPUSH_ASK_TIME '$ASK_TIME' (expected HH:MM, e.g. 21:00); using 21:00" >> "$LOGFILE"
  ASK_TIME="21:00"
  ASK_MIN=$(ask_time_minutes "$ASK_TIME")
fi
LAST_ASK_DATE=""
while true; do
  NOW_HM=$(date '+%H:%M')
  TODAY=$(date '+%Y-%m-%d')
  NOW_MIN=$(ask_time_minutes "$NOW_HM") || NOW_MIN=0

  if [ "$NOW_MIN" -ge "$ASK_MIN" ] && [ "$LAST_ASK_DATE" != "$TODAY" ]; then
    LAST_ASK_DATE="$TODAY"
    "$AUTO" --ask >> "$LOGFILE" 2>&1 &
  fi

  sleep 15 9>&- &
  wait $!
done
