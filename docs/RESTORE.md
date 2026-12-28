# Restore runbook

How to get the photo server back after something goes wrong. No secrets are stored in this file; it points to where each secret lives.

Immich's official restore docs are the source of truth for the database steps: https://docs.immich.app/administration/backup-and-restore/. The commands below follow them as of Dec 2026. If Immich changes the procedure, follow the official page.

**Time estimate:** the first full upload to OneDrive took about 7 hours, so a full download should take a similar amount of time. Plan for most of a day.

## What is backed up, and where

| Thing | Server SSD | OneDrive (restic) | Seagate (offsite) | GitHub |
|---|---|---|---|---|
| Photos and videos (`library/`) | yes | yes | yes, as of its last refresh | no |
| Immich nightly DB dumps (`library/backups/`) | yes | yes | as of last refresh | no |
| Thumbnails and transcoded video | yes | **no** (regenerated) | no | no |
| `docker-compose.yml`, scripts, cron, `.env.example` | yes | no | no | yes |
| `.env` (real values) | yes | **no** | no | **no** |
| restic password file, rclone config, `~/.healthchecks`, SSH keys | yes | **no** | no | **no** |

Everything in the "no" cells under OneDrive and Seagate has to be recreated by hand during a rebuild. That is by design: secrets stay out of backups and out of git.

## Secrets checklist

Keep these somewhere that survives the server dying (password manager plus paper). Never store the Seagate's LUKS passphrase in the same bag or house as the drive.

- restic repository password
- Microsoft account login for the OneDrive that holds the repo (family plan)
- LUKS passphrase for the Seagate (two paper copies, two places)
- Immich database password (`DB_PASSWORD`). **Save this one too.** If a restored dump overwrites the database user's password, the app needs the original to connect.
- Tailscale, GitHub and healthchecks.io account logins

## Scenario 1: a few photos were deleted

1. Check Immich's trash first. Deleted items stay there for a while (30 days by default).
2. Otherwise find them in the restic repo:

```bash
export RESTIC_REPOSITORY=rclone:onedrive:immich-restic
export RESTIC_PASSWORD_FILE=$HOME/.restic-pass

restic snapshots                      # list snapshots (7 daily, 4 weekly, 6 monthly, 3 yearly kept)
restic find "IMG_1234.HEIC"           # shows which snapshots contain it, and the path
restic restore <snapshot-id> --target ~/restore --include "<path from find>"
```

3. **Re-upload the restored files through Immich** (web or app) instead of copying them into `library/`. Immich tracks files in its database, so files dropped in by hand won't show up.

## Scenario 2: database broken or a bad upgrade

Immich writes a database dump every night at 02:00 UTC into `~/immich-app/library/backups/` (and restic backs that folder up). Manual dumps made before upgrades live in the home folder.

**Rules before you start**
- Restore into the **same Immich version as the dump, or newer**, never older. The version is in the dump's file name.
- The official procedure needs a **fresh database**: the Immich server must not have started against it yet. That is why the steps below start only the database container.
- Move the old database folder aside instead of deleting it. If the restore fails, you still have it.

```bash
cd ~/immich-app
docker compose down
mv postgres postgres.broken-$(date +%F)

docker compose pull
docker compose create          # creates containers without starting them
docker start immich_postgres
sleep 15                       # let Postgres initialize
```

Now check which kind of dump you have:

```bash
zcat <dump>.sql.gz | head -n 5
```

- If it says **"PostgreSQL database cluster dump"**, it came from `pg_dumpall` (my manual pre-upgrade dumps):

```bash
gunzip --stdout <dump>.sql.gz \
  | docker exec -i immich_postgres psql --username=postgres
```

- Otherwise it is a single-database dump (Immich's own format). Use the official command, with your values from `.env`:

```bash
gunzip --stdout <dump>.sql.gz \
  | docker exec -i immich_postgres psql --dbname=<DB_DATABASE_NAME> --username=<DB_USERNAME> \
      --single-transaction --set ON_ERROR_STOP=on
```

Then:

```bash
docker compose up -d
docker compose logs --tail 50 immich-server
```

Log in and spot-check. If it can't connect to the database, see "DB password mismatch" in the mix-ups below.

## Scenario 3: full rebuild (SSD or PC died)

1. **Install Ubuntu Server** on the replacement. Using the same username keeps the scripts' paths identical (they use `$HOME`, so any username works).
2. **Basics:** SSH keys only, then install Docker, Tailscale, `restic`, `rclone`, `git`, `tmux`. Join Tailscale and note the new address: `tailscale ip -4`.
3. **Reconnect OneDrive:** run `rclone config` and recreate a remote named `onedrive` (personal OneDrive, the account that holds the repo). Test with `rclone lsd onedrive:`.
4. **Restic password:** put it in `~/.restic-pass` and run `chmod 600 ~/.restic-pass`. Test:

```bash
restic -r rclone:onedrive:immich-restic --password-file ~/.restic-pass snapshots
```

5. **Get the config from git:** clone this repo (HTTPS if it is public, or create a new deploy key if private). Copy `docker-compose.yml` into `~/immich-app/`.
6. **Create `.env`** from `.env.example`: set `DB_PASSWORD` (the original, from the password manager), `TS_IP` (from step 2), and `IMMICH_VERSION` (the version in the dump's file name, or newer). Keep `UPLOAD_LOCATION=./library` and `DB_DATA_LOCATION=./postgres`.
7. **Restore the library into a staging folder:**

```bash
restic -r rclone:onedrive:immich-restic --password-file ~/.restic-pass \
  restore latest --target ~/restore
```

   Files land under `~/restore/<original absolute path>`; use `find ~/restore -maxdepth 5 -name library` to see it.
8. **Copy into place.** Trailing slashes matter: they mean "the contents of":

```bash
mkdir -p ~/immich-app/library
rsync -aH --info=progress2 ~/restore/<path-to>/library/ ~/immich-app/library/
ls -a ~/immich-app/library     # expect upload, library, profile, backups; thumbs and encoded-video are absent by design
```

   Restore the **whole** folder, hidden `.immich` marker files included. Don't cherry-pick files.
9. **Restore the database** with the Scenario 2 steps, starting from `docker compose pull` (there is no old `postgres` folder to move aside). Use the newest dump in `library/backups/`.
10. **Start everything:** `docker compose up -d`, log in, then in Immich go to Administration → Jobs and run the thumbnail and video jobs for "missing" items so the excluded thumbnails and transcodes get regenerated. This takes a while.
11. **Put the scripts back:** copy `scripts/` to `~`, recreate `~/.healthchecks` (URLs from the healthchecks.io dashboard, `chmod 600`), then `crontab cron/crontab.example`. Run `~/restic-nightly.sh` once by hand and check the check turns green.
12. **Update the apps** if the Tailscale address changed (phone app login screen, which means logging out first).
13. Disable Tailscale key expiry for the new server (see mix-ups).
14. Delete `~/restore` once everything is verified.

## Scenario 4: server and OneDrive are both gone (use the Seagate)

The Seagate holds a plain rsync copy of `library/` (including `backups/`), encrypted with LUKS2, as of its last refresh. Anything added since then exists only on OneDrive.

```bash
lsblk                                         # find the drive, e.g. sdb1
sudo cryptsetup open /dev/sdX1 offsite        # type the passphrase by hand, don't paste
sudo mkdir -p /mnt/seagate
sudo mount /dev/mapper/offsite /mnt/seagate
rsync -aH --info=progress2 /mnt/seagate/library/ ~/immich-app/library/
sudo umount /mnt/seagate && sudo cryptsetup close offsite
```

Then continue with the database and startup steps from Scenario 3 (steps 9 to 13).

**If the drive won't unlock** and the header may be damaged, restore the LUKS header from the encrypted copy kept on the Mac and the USB stick: `sudo cryptsetup luksHeaderRestore /dev/sdX1 --header-backup-file <header image>`. This overwrites the header, so only do it if unlocking fails.

## After any restore

- Compare totals in Immich with what you expect (about 7.9k photos and 1.5k videos at the start, more now).
- Spot-check old photos, a video, and a recent upload.
- Run the nightly backup by hand and confirm the healthchecks dashboard shows success.
- Note what happened and what you'd change in this document.

## Practice once

The database restore is the one piece that hasn't been drilled. Try it on the Mac with Docker Desktop against a scratch Immich instance, using a copy of a nightly dump. Do it before you need it.

## Common mix-ups

- **Tailscale key expiry.** By default a device's Tailscale key expires after 180 days, and then it falls off the tailnet. Because Immich only listens on the Tailscale address, you would lose access remotely. Fix it now: Tailscale admin console → Machines → the server's menu → Disable Key Expiry.
- **Restoring over live data.** Always restore into a staging folder (`--target ~/restore`), then copy. Restoring straight onto `/` can overwrite files you wanted to keep.
- **Copying files into `library/` by hand.** Immich won't see them. Re-upload through the app, or restore the database to match.
- **Empty `thumbs/` and `encoded-video/` after a restore.** Expected: they are excluded on purpose. Run the "missing" jobs.
- **DB password mismatch.** If a restored `pg_dumpall` dump replaces the database user's password, the server can't connect with the new `.env` value. Check the server logs for authentication errors, and set `DB_PASSWORD` to the original.
- **Version mismatch.** A dump from a newer Immich can't be restored into an older one. Pin the version in `.env`; never rely on a floating tag.
- **Mixing up the two backup copies.** OneDrive holds an encrypted restic repo (opaque blobs in the web UI, not browsable). The Seagate holds plain files behind LUKS. Never edit or delete anything inside the OneDrive `immich-restic` folder by hand.
- **OneDrive sync trap.** Any new device that signs into OneDrive and syncs everything will download the full repo, and deletions there can sync back. Untick `immich-restic` in "Choose folders" on every new device.
- **Manual `restic forget --prune`.** It permanently removes snapshots. The retention script does this weekly; if you run it by hand, add `--dry-run` first.
- **`rsync --delete`.** When refreshing the Seagate, `--delete` mirrors deletions too. Always dry-run with `-n` first, and check trailing slashes on source and destination.
- **Lost restic password.** The repo is unreadable without it. Keep two copies in two places.
- **Typing LUKS passphrases.** Pasting was unreliable before. Type it by hand and test unlocking before trusting the drive.
- **Reading healthchecks alerts.** "Failed" means the script ran and restic reported an error. "Late" or "down" means no ping arrived: the server is off, cron stopped, or there is no internet.
- **OneDrive token or plan trouble.** If uploads start failing, run `rclone config reconnect onedrive:`. If the family plan changes or lapses, uploads stop, which is why a second provider is on the to-do list.
- **UTC timestamps.** The server and its logs are in UTC. The 03:00 UTC backup runs in the evening US time.
- **Phone uploads.** iOS limits background uploads, so open the Immich app now and then and check the backed-up count.
- **Docker leftovers.** Old images pile up after upgrades; `docker system df` shows usage and `docker image prune` clears unused ones.
