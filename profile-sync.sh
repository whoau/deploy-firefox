#!/bin/sh
# SAP BTP Cloud Foundry: persist a Firefox profile in Object Store (S3).
# Requires: python3 + boto3 in the image, and an objectstore service bound
# to the app (credentials arrive via VCAP_SERVICES).
# Optional: PROFILE_BACKUP_PASSWORD -> encrypt the tarball with openssl.
set -eu

PROFILE_DIR="${PROFILE_DIR:-/config}"
OBJECT_KEY="${OBJECT_KEY:-firefox-profile.tar.gz}"
BACKUP_INTERVAL="${BACKUP_INTERVAL:-600}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

eval "$(python3 - <<'PY'
import json, os, shlex
vcap = json.loads(os.environ["VCAP_SERVICES"])
cred = vcap["objectstore"][0]["credentials"]
for name, key in [
    ("AWS_ACCESS_KEY_ID", "access_key_id"),
    ("AWS_SECRET_ACCESS_KEY", "secret_access_key"),
    ("AWS_DEFAULT_REGION", "region"),
    ("BUCKET", "bucket"),
]:
    print(f"export {name}={shlex.quote(str(cred[key]))}")
PY
)"

s3() {
  python3 - "$@" <<'PY'
import os, sys, boto3
s3 = boto3.client("s3", region_name=os.environ["AWS_DEFAULT_REGION"])
bucket, cmd = os.environ["BUCKET"], sys.argv[1]
if cmd == "get":
    try:
        s3.download_file(bucket, sys.argv[2], sys.argv[3])
    except Exception as e:
        print(f"download skipped: {e}", file=sys.stderr); sys.exit(1)
elif cmd == "put":
    s3.upload_file(sys.argv[3], bucket, sys.argv[2])
PY
}

encrypt() {
  if [ -n "${PROFILE_BACKUP_PASSWORD:-}" ]; then
    openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:PROFILE_BACKUP_PASSWORD
  else cat; fi
}
decrypt() {
  if [ -n "${PROFILE_BACKUP_PASSWORD:-}" ]; then
    openssl enc -d -aes-256-cbc -pbkdf2 -pass env:PROFILE_BACKUP_PASSWORD
  else cat; fi
}

restore() {
  if s3 get "$OBJECT_KEY" "$WORK/profile.tgz"; then
    mkdir -p "$(dirname "$PROFILE_DIR")"
    decrypt < "$WORK/profile.tgz" | tar -xzf - -C "$(dirname "$PROFILE_DIR")"
    echo "[profile-sync] restored $PROFILE_DIR from s3://$BUCKET/$OBJECT_KEY"
  else
    echo "[profile-sync] no backup found, starting with a fresh profile"
  fi
}

backup() {
  [ -d "$PROFILE_DIR" ] || return 0
  stage="$WORK/stage"; rm -rf "$stage"; mkdir -p "$stage"
  cp -a "$PROFILE_DIR" "$stage/" 2>/dev/null || true
  find "$stage" -type d \( -name cache2 -o -name startupCache -o -name shader-cache \) -prune -exec rm -rf {} + 2>/dev/null || true
  tar -czf - -C "$stage" "$(basename "$PROFILE_DIR")" | encrypt > "$WORK/profile.tgz"
  s3 put "$OBJECT_KEY" "$WORK/profile.tgz"
  echo "[profile-sync] backed up $PROFILE_DIR -> s3://$BUCKET/$OBJECT_KEY"
}

case "${1:-}" in
  restore) restore ;;
  backup)  backup ;;
  loop)
    while true; do sleep "$BACKUP_INTERVAL"; backup || true; done ;;
  run)
    shift
    restore || true
    ( while true; do sleep "$BACKUP_INTERVAL"; backup || true; done ) &
    LOOP_PID=$!
    "$@" &
    APP_PID=$!
    trap 'kill "$LOOP_PID" 2>/dev/null || true; backup || true; kill "$APP_PID" 2>/dev/null || true' TERM INT
    wait "$APP_PID"
    ;;
  *) echo "usage: $0 restore|backup|loop|run <command...>" >&2; exit 1 ;;
esac
