#!/bin/sh
# Best-effort final backup on shutdown. Cloud Foundry may kill the
# container quickly, so the periodic backup is the real safety net.
if [ -n "${VCAP_SERVICES:-}" ]; then
  timeout 25 /usr/local/bin/profile-sync.sh backup || true
fi
