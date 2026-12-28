#!/bin/bash
export PATH=/usr/local/bin:/usr/bin:/bin
source $HOME/.healthchecks
LOG=$HOME/restic-retention.log
curl -fsS -m 10 --retry 3 "$HC_RETENTION/start" >/dev/null 2>&1
{
echo "=== $(date) retention start ==="
restic -r rclone:onedrive:immich-restic --password-file $HOME/.restic-pass forget \
  --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --keep-yearly 3 --prune
rc=$?
echo "=== $(date) retention finished, exit code $rc ==="
} >> "$LOG" 2>&1
if [ "$rc" -eq 0 ]; then
  curl -fsS -m 10 --retry 3 "$HC_RETENTION" >/dev/null 2>&1
else
  curl -fsS -m 10 --retry 3 "$HC_RETENTION/fail" >/dev/null 2>&1
fi
exit "$rc"
