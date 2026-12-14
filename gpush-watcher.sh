#!/usr/bin/env bash

LOGFILE="$HOME/.gpush.log"
LOCKFILE="/tmp/gpush-watcher-$USER.lock"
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
  "$HOME/.local/bin/gpush-auto.sh" --silent >> "$LOGFILE" 2>&1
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

LAST_ASK_DATE=""
while true; do
  CURRENT_HM=$(date '+%H:%M')
  TODAY=$(date '+%Y-%m-%d')

  if [ "$CURRENT_HM" = "21:00" ] && [ "$LAST_ASK_DATE" != "$TODAY" ]; then
    LAST_ASK_DATE="$TODAY"
    "$HOME/.local/bin/gpush-auto.sh" --ask >> "$LOGFILE" 2>&1 &
  fi

  sleep 15 9>&- &
  wait $!
done
