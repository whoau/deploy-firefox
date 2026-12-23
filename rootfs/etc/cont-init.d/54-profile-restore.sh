#!/bin/sh
# Runs before the Firefox service starts (55-* in jlesage baseimage).
# Restore the profile from Object Store, then back it up periodically.
if [ -n "${VCAP_SERVICES:-}" ]; then
  /usr/local/bin/profile-sync.sh restore || echo "[profile-restore] restore failed, continuing"
  nohup /usr/local/bin/profile-sync.sh loop > /tmp/profile-sync.log 2>&1 &
else
  echo "[profile-restore] VCAP_SERVICES not set, profile persistence disabled"
fi
