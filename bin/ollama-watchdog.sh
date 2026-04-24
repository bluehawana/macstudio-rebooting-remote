#!/bin/bash
#
# Run every 60s. If Ollama stops answering, kick it — launchd's KeepAlive
# will respawn it.
#

set -u
source /usr/local/macstudio/etc/config

log() { echo "[$(date '+%F %T')] $*"; }

if curl -fsS --max-time 10 "http://127.0.0.1:$OLLAMA_PORT/api/tags" >/dev/null 2>&1; then
  exit 0
fi

log "Ollama unresponsive on 127.0.0.1:$OLLAMA_PORT — kickstarting"
launchctl kickstart -k system/com.macstudio.ollama
