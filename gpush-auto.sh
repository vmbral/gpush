#!/usr/bin/env bash
# Backward-compatible entry point for gpush-watcher.sh -- delegates to gpush.
exec "$HOME/.local/bin/gpush" auto "$@"
