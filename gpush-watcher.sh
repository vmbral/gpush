#!/usr/bin/env bash
# gpush watcher: asks once a day at/after GPUSH_ASK_TIME (default 21:00) with
# zenity, and auto-pushes silently when the session ends (logout / DBus
# disconnect). Delegates to gpush via gpush-auto.sh next to this script.

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
AUTO="$SELF_DIR/gpush-auto.sh"
[ -x "$AUTO" ] || AUTO="$HOME/.local/bin/gpush-auto.sh"

LOGFILE="$HOME/.gpush.log"
LOCKFILE="/tmp/gpush-watcher-${USER:-$(id -un)}.lock"
ASK_TIME="${GPUSH_ASK_TIME:-21:00}"
exec 9>"$LOCKFILE"
flock -n 9 || exit 0

export GIT_TERMINAL_PROMPT=0
PUSHED=0
echo "[$(date '+%Y-%m-%d %H:%M:%S')] Watcher started (PID $$)" >> "$LOGFILE"

on_logout() {
  trap '' TERM HUP INT
  [ "$PUSHED" -eq 1 ] && exit 0
  PUSHED=1
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] Logout detected, running auto-push..." >> "$LOGFILE"
  pkill -P $$ 2>/dev/null
  "$AUTO" --silent >> "$LOGFILE" 2>&1
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] Auto-push finished (exit $?)" >> "$LOGFILE"
  exit 0
}
trap on_logout TERM HUP INT EXIT

if [ -n "$DBUS_SESSION_BUS_ADDRESS" ] && command -v dbus-monitor >/dev/null 2>&1; then
  (
    dbus-monitor --session "type='signal',interface='org.freedesktop.DBus',member='Disconnected'" >/dev/null 2>&1
    kill -TERM $$ 2>/dev/null
  ) 9>&- &
fi

# Trigger once per day when the clock is at/after ASK_TIME -- not only on the
# exact minute, so a laptop asleep during that minute still asks on resume.
ASK_MIN=$(( 10#${ASK_TIME%%:*} * 60 + 10#${ASK_TIME##*:} ))
LAST_ASK_DATE=""
while true; do
  NOW_HM=$(date '+%H:%M')
  TODAY=$(date '+%Y-%m-%d')
  NOW_MIN=$(( 10#${NOW_HM%%:*} * 60 + 10#${NOW_HM##*:} ))

  if [ "$NOW_MIN" -ge "$ASK_MIN" ] && [ "$LAST_ASK_DATE" != "$TODAY" ]; then
    LAST_ASK_DATE="$TODAY"
    "$AUTO" --ask >> "$LOGFILE" 2>&1 &
  fi

  sleep 15 9>&- &
  wait $!
done
