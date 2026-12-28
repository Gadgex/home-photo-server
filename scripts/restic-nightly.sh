#!/bin/bash
export PATH=/usr/local/bin:/usr/bin:/bin
source $HOME/.healthchecks
LOG=$HOME/restic-nightly.log
curl -fsS -m 10 --retry 3 "$HC_NIGHTLY/start" >/dev/null 2>&1
{
echo "=== $(date) backup start ==="
restic -r rclone:onedrive:immich-restic --password-file $HOME/.restic-pass backup \
  $HOME/immich-app/library \
  --exclude $HOME/immich-app/library/thumbs \
  --exclude $HOME/immich-app/library/encoded-video
rc=$?
echo "=== $(date) backup finished, exit code $rc ==="
} >> "$LOG" 2>&1
if [ "$rc" -eq 0 ]; then
  curl -fsS -m 10 --retry 3 "$HC_NIGHTLY" >/dev/null 2>&1
else
  curl -fsS -m 10 --retry 3 "$HC_NIGHTLY/fail" >/dev/null 2>&1
fi
exit "$rc"
