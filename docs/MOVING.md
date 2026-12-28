# Moving the server (new apartment)

Immich only listens on the server's Tailscale address, and the phone and Mac connect through Tailscale. So the router, the LAN address and the building's network barely matter. The things that matter are power, a network cable (or Wi-Fi), and a clean shutdown.

## Before the move

- [ ] **Check the backups are green.** Latest nightly run succeeded (exit code 0) and the healthchecks dashboard shows success.
- [ ] **Take a fresh manual dump and backup** the day before: `docker exec -t immich_postgres pg_dumpall --clean --if-exists --username=postgres | gzip > ~/immich-predump-$(date +%F).sql.gz`, then `~/restic-nightly.sh`.
- [ ] **Disable Tailscale key expiry** for the server (admin console → Machines → menu → Disable Key Expiry). Otherwise a long gap offline can end with the key expired and no way back in remotely.
- [ ] **Decide how it connects at the new place.** Ethernet is strongly preferred. If you will have to use Wi-Fi, configure it in netplan while you are still on the old network and test it with `sudo netplan try`. A server with no network and no Wi-Fi config is unreachable until you plug in a monitor and keyboard.
- [ ] **Know the new router's admin login**, and keep a spare Ethernet cable plus a monitor and keyboard (or a way to borrow them) on hand.
- [ ] **Write down** the server's Ethernet MAC address (`ip link`) so you can set a DHCP reservation on the new router if you want one.
- [ ] **Leave the Seagate where it is** (Utah). It is not part of the move. Note the date of its last refresh.
- [ ] Optional: pause the two checks on the healthchecks.io dashboard, or just expect "late" alert emails while the server is off.

## Moving day

1. Shut down properly: `sudo shutdown now`. Wait for the lights and fans to stop. Don't use suspend, and don't pull the plug while it's running.
2. Unplug everything. Move it upright, and keep the SSD in the case. Avoid knocks and heat in a car.
3. Dust it out gently once it's off and unplugged.

## After the move

1. Plug into a **surge protector** (a small UPS is better), connect Ethernet, and power on.
2. Wait a few minutes, then check the Tailscale admin console or your phone: the server should show as connected. Tailscale works through almost any home router and ISP, including ones that block incoming connections.
3. Check the stack from an SSH session over Tailscale:

```bash
docker compose -f ~/immich-app/docker-compose.yml ps
ss -tlnp | grep 2283        # should show only the 100.x Tailscale address
timedatectl                 # server stays on UTC; cron times are unchanged
```

4. If the Tailscale address changed (rare), update `TS_IP` in `~/immich-app/.env`, run `docker compose up -d`, and update the apps if they use the numeric address.
5. Open the Immich app on the phone and the web UI on the Mac. Check photos load and a new photo uploads.
6. Run `~/restic-nightly.sh` once by hand. The first night after a move may be slower if the new internet connection is slower. Confirm the healthchecks check turns green, then un-pause it if you paused it.
7. **Do not forward any ports** on the new router. If you want a LAN reservation, set it on the new router using the MAC address, but nothing depends on it.
8. Re-test from outside: with Wi-Fi and Tailscale off on the phone, `http://<server's public IPv6>:2283` should time out. The Tailscale-only binding protects you regardless of the new router's firewall defaults.
9. Update the README if anything about the setup changed (power, network, location).

## If it doesn't come back

| Symptom | Likely cause | What to try |
|---|---|---|
| Not in the Tailscale machine list | No network, or Tailscale key expired | Check the cable and router; at the console run `tailscale status`; if expired, `sudo tailscale up --force-reauth` (do this locally, not over SSH) |
| In Tailscale, but Immich won't load | Container didn't start, or started before Tailscale was up | SSH in, `cd ~/immich-app && docker compose up -d`, then check logs |
| Nothing at all | Power or hardware | Check the surge protector and PSU; try a monitor; reseat the cables |
| Works, but backups fail | New ISP or an OneDrive token problem | Check `~/restic-nightly.log`; run `rclone lsd onedrive:`; `rclone config reconnect onedrive:` if needed |

If the SSD or the PC itself got damaged in the move, see [RESTORE.md](RESTORE.md). The SSD will boot in any other PC.

## Common mix-ups when moving

- **Assuming the LAN address is the server's identity.** It isn't. Access is by Tailscale name or address.
- **Opening router ports "just to test".** Don't. Immich is intentionally unreachable from the LAN and internet.
- **Forgetting the key expiry setting.** An expired key plus a Tailscale-only server means no remote way back in.
- **No Ethernet at the new place.** Prepare Wi-Fi or a powerline adapter beforehand.
- **Moving it while running.** Shut down cleanly to avoid database or filesystem trouble.
- **Healthchecks noise.** "Late" alerts during the move are expected; they are the alert system working.
- **Timezone confusion.** Server time stays UTC wherever it moves.
