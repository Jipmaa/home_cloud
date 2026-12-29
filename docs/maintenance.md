# Maintenance

## Health and logs

```bash
sudo ./scripts/healthcheck.sh
docker compose ps
docker compose logs --tail=100 app db redis
```

The health script checks each container's Compose health state, PostgreSQL readiness, Redis response and Nextcloud `occ status`.

### Privacy-preserving operational reports

The systemd monitor runs every 15 minutes. The daily report summarizes the prior Paris calendar day. Both write compact JSON records to the system journal. The monitor records service state, HTTPS status, available space on the Nextcloud data HDD, available RAM, load, optional Pi temperature, Tailscale peer counts, HTTP request counts grouped by status class, and whether the remote-backup timer is active. It never writes peer identities, IP addresses, URLs, paths, usernames or filenames.

The daily activity report counts distinct files with Nextcloud `file_created` and `file_changed` activity, grouped by MIME type. This is a count of recorded file activity, not bytes transferred or a guaranteed count of successful phone uploads; downloads are not counted. Nextcloud's own Activity database retains its normal file metadata separately. Docker/Apache diagnostic logs can include request URLs and are accessible to root and Docker administrators; Docker logs have bounded rotation.

Install the included units on the Pi from the project directory after the Nextcloud stack and remote-backup timer are configured:

```bash
sudo install -m 755 scripts/monitor.sh /opt/nextcloud-pi/scripts/monitor.sh
sudo install -m 755 scripts/transfer-summary.sh /opt/nextcloud-pi/scripts/transfer-summary.sh
sudo install -m 644 systemd/nextcloud-pi-monitor.service /etc/systemd/system/
sudo install -m 644 systemd/nextcloud-pi-monitor.timer /etc/systemd/system/
sudo install -m 644 systemd/nextcloud-pi-transfer-summary.service /etc/systemd/system/
sudo install -m 644 systemd/nextcloud-pi-transfer-summary.timer /etc/systemd/system/
sudo install -d -m 755 /etc/systemd/journald.conf.d
sudo install -m 644 systemd/journald-nextcloud.conf.example /etc/systemd/journald.conf.d/nextcloud-pi.conf
sudo systemd-analyze verify /etc/systemd/system/nextcloud-pi-monitor.service /etc/systemd/system/nextcloud-pi-transfer-summary.service
sudo systemctl daemon-reload
sudo systemctl restart systemd-journald
sudo systemctl enable --now nextcloud-pi-monitor.timer nextcloud-pi-transfer-summary.timer
sudo systemctl start nextcloud-pi-monitor.service nextcloud-pi-transfer-summary.service
```

The journal is persistent and capped at 200 MiB with a 90-day age limit. Review `SystemKeepFree=1G` against the Pi system disk; increase it if the operating system needs more reserved free space. Read reports with:

```bash
sudo journalctl -u nextcloud-pi-monitor.service --since today
sudo journalctl -u nextcloud-pi-transfer-summary.service --since today
sudo systemctl list-timers 'nextcloud-pi-*'
sudo journalctl --disk-usage
```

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
