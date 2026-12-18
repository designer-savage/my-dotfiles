#!/usr/bin/env bash
# Explicit restarts avoid recompiling the live overview on each editor save.
export QS_DISABLE_FILE_WATCHER=1
exec quickshell --no-duplicate --daemonize
