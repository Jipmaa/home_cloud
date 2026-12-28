# Troubleshooting

Use the owner account over Tailscale SSH when the Pi is away from home. If it is unreachable, first confirm that the home router/ONT and Pi have power and internet. Remote access cannot work while the power or internet path is down.

## Docker did not start after boot

The systemd HDD guard intentionally blocks Docker when the expected HDD is absent or has a different filesystem UUID. Inspect:

```bash
systemctl status docker
journalctl -u docker -b --no-pager
findmnt
sudo ./scripts/check-storage-mount.sh
```

Mount the intended disk by its UUID, confirm the data path and `.ocdata`, then restart Docker. Do not remove the `ExecStartPre` guard to get the cloud online against an unmounted directory.

## Nextcloud is unavailable over HTTPS

```bash
systemctl status tailscaled docker
docker compose ps
sudo tailscale serve status
sudo ./scripts/healthcheck.sh
```

Confirm the owner or family device is approved and connected to the tailnet, the MagicDNS name is correct, and Serve has a background HTTPS proxy to `http://127.0.0.1:8080`. Check the Pi HDD health and Docker logs before restarting containers repeatedly.

## Nightly backup failed

```bash
systemctl status nextcloud-remote-backup.timer nextcloud-remote-backup.service
journalctl -u nextcloud-remote-backup.service --since yesterday
```

Confirm the laptop is awake, reachable over Tailscale SSH, and its backup HDD is mounted at the configured path. Check free space and the Pi-side Restic password/SSH host key. After fixing the cause, run `sudo ./scripts/backup.sh` and confirm a new `restic snapshots --tag nextcloud` entry before relying on it.

## Restore refuses a snapshot

The current script requires a manifest and config, app and theme archives. It also requires the exact recorded Nextcloud image tag and matching PostgreSQL major version. Stop before replacing any live files; see [recovery.md](recovery.md) to plan compatibility and an isolated restore drill.

## UPS shuts the Pi down

Check mains power and UPS status, then wait for the configured automatic output restart and Pi boot. If the UPS is not reporting battery state correctly, do not disable its monitoring or repeatedly cut power; inspect NUT logs and the model-specific setup in [ups.md](ups.md).
