#!/bin/bash
#
# Preload each configured model into RAM after boot.
# Sending an empty-prompt /api/generate with keep_alive="24h" forces Ollama
# to load the weights and hold them resident — so the first chatbot request
# hits warm weights instead of cold-loading for 20-40 seconds.
#

set -u
source /usr/local/macstudio/etc/config

log() { echo "[$(date '+%F %T')] $*"; }

# Wait for Ollama to answer (up to 120s) — daemon may still be starting
for i in $(seq 1 60); do
  if curl -fsS --max-time 2 "http://127.0.0.1:$OLLAMA_PORT/api/tags" >/dev/null 2>&1; then
    log "Ollama is up (after ${i} tries)"
    break
  fi
  sleep 2
done

if [[ -z "${WARMUP_MODELS// }" ]]; then
  log "No WARMUP_MODELS configured — nothing to preload."
  exit 0
fi

for m in $WARMUP_MODELS; do
  log "Warming $m"
  # keep_alive=24h holds the model resident after this single empty request
  if curl -fsS --max-time 300 "http://127.0.0.1:$OLLAMA_PORT/api/generate" \
       -H 'Content-Type: application/json' \
       -d "{\"model\":\"$m\",\"prompt\":\"\",\"keep_alive\":\"24h\"}" >/dev/null; then
    log "  ok: $m loaded"
  else
    log "  FAIL: $m did not load (is it pulled? try: ollama pull $m)"
  fi
done

log "Warmup complete"
