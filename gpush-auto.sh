#!/usr/bin/env bash
# Backward-compatible entry point for gpush-watcher.sh -- delegates to gpush.
# Looks for gpush next to itself first so any --prefix install works.
self_dir=$(cd "$(dirname "$0")" && pwd)
if [ -x "$self_dir/gpush" ]; then exec "$self_dir/gpush" auto "$@"; fi
exec gpush auto "$@"
