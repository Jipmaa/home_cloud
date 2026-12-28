# Maintenance

## Health and logs

```bash
sudo ./scripts/healthcheck.sh
docker compose ps
docker compose logs --tail=100 app db redis
```

The health script checks each container's Compose health state, PostgreSQL readiness, Redis response and Nextcloud `occ status`.

Docker keeps each service's JSON log files within the configured rotation limits. Check system-disk use as well as HDD capacity. After the Pi's actual RAM and workload are known, inspect `free -h`, `docker stats --no-stream` and PostgreSQL/Nextcloud logs before considering memory limits or database tuning; do not apply guessed resource caps to the photo server.

## Updates

Nextcloud and database images use explicit tags. Before updating, review upstream security releases, supported Nextcloud upgrade paths and the target image's ARM64 availability. Edit image tags in `docker-compose.yml` deliberately. Then run:

```bash
sudo ./scripts/update.sh
```

The script runs the remote backup first, pulls the configured tags, recreates services and checks health. A Nextcloud major upgrade may run a one-way database migration. Do not skip major versions or assume a downgrade is supported; restore the pre-update snapshot to roll back.

## Routine checks

- Confirm the Pi HDD mount after boot with `findmnt`. On the laptop, confirm its backup HDD is mounted before the nightly window.
- After a planned reboot, confirm `systemctl is-active docker tailscaled`, `docker compose ps`, `sudo tailscale serve status`, and a remote `tailscale ssh cloudadmin@<Pi-MagicDNS-name>` from the owner's client.
- Check free space with `df -h` on the Pi HDD, laptop HDD and Pi system disk. Review repository use with `restic stats` from the root-shell setup described in [remote-backup.md](remote-backup.md).
- Confirm the backup timer and latest service result with `systemctl list-timers nextcloud-remote-backup.timer` and `journalctl -u nextcloud-remote-backup.service`.
- Review `docker compose logs`, Tailscale status and Nextcloud admin warnings.
- Take backups before configuration changes and after important data changes; monitor backup completion and periodically rehearse restore.
- Keep Tailscale native on the host. Do not add a public reverse proxy or enable Funnel as a shortcut.

## Stop and restart

```bash
docker compose stop
docker compose start
sudo ./scripts/healthcheck.sh
```

Before removing containers or volumes, understand that `docker compose down -v` deletes named database/application volumes. It is not a routine restart command.
