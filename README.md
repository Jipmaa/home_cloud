# home_cloud: Nextcloud on Raspberry Pi 5

This repository prepares a private, self-hosted Nextcloud deployment for a household on Raspberry Pi 5, primarily for family photos and also for documents. The Pi and 2 TB USB HDD are not assumed to be available yet; the HDD mount point is deliberately a required value rather than a guessed path.

## Architecture

- Raspberry Pi OS 64-bit runs Docker Engine and Compose.
- Docker runs the official Nextcloud Apache image, PostgreSQL, Redis and Nextcloud cron worker. PostgreSQL and Redis use a private internal network.
- PostgreSQL and Nextcloud application/config state use named Docker volumes. User files live on the separately mounted HDD; Redis is an ephemeral cache/locking service.
- Tailscale runs natively on Raspberry Pi OS. Nextcloud binds only to Pi loopback; Tailscale Serve provides private HTTPS over the tailnet.
- No router port forwarding, Tailscale Funnel, public listener, MCP server or secrets are part of this initial deployment.

Start with the complete [installation guide](docs/guide-installation-complet.md), which walks through every device and operation in order. The focused guides cover [architecture](docs/architecture.md), [installation](docs/installation.md), [storage](docs/storage.md), [UPS and power protection](docs/ups.md), [security](docs/security.md), [backup](docs/backup.md), [remote backup](docs/remote-backup.md), [maintenance](docs/maintenance.md), [troubleshooting](docs/troubleshooting.md), and [recovery](docs/recovery.md). `recap.md` is a summary; the detailed docs are authoritative for procedures.

For household accounts, phone uploads, sharing and storage planning, see [family usage](docs/family-usage.md). The [maintenance guide](docs/maintenance.md) documents bounded, privacy-preserving health and file-activity reports.

## What can be done now on Windows

Review and edit this repository, copy `.env.example` to `.env` on the future Pi, and generate unique secrets. Docker Compose validation can be run locally if Docker Desktop is installed. Do not start the stack on Windows: its Linux bind mount and deployment paths are intended for the Pi.

## Raspberry Pi installation outline

1. Install Raspberry Pi OS 64-bit, update it, and install Docker Engine with the official Docker instructions for Debian/Raspberry Pi OS.
2. Attach and identify the HDD, partition and format it manually as EXT4, then mount it persistently by UUID. Follow [storage.md](docs/storage.md); formatting erases the selected device.
3. Install and authenticate native Tailscale, enable MagicDNS, and note the Pi's MagicDNS name.
4. Copy this repository to the Pi. Create `.env` from `.env.example`; set the actual Pi HDD paths, MagicDNS names for both machines, strong unique passwords, and the laptop's mounted backup repository path.
5. From this directory, run `docker compose config`, then `docker compose up -d`, and `sudo ./scripts/healthcheck.sh`.
6. Prepare the laptop's Tailscale, SSH/SFTP and mounted backup HDD. Install Restic on the Pi, initialize the encrypted repository once, and install the provided nightly systemd timer. See [remote-backup.md](docs/remote-backup.md).
7. On the Pi, run `sudo tailscale serve --bg http://127.0.0.1:8080`. Open the resulting HTTPS MagicDNS URL and complete the initial sign-in.

Detailed commands and prerequisites are in [installation.md](docs/installation.md). Commands that partition or format disks must be reviewed and run manually only after checking the device identity.

## Operations

```bash
docker compose ps
sudo ./scripts/healthcheck.sh
sudo ./scripts/backup.sh
sudo ./scripts/update.sh
```

The nightly remote backup stores an encrypted, deduplicated Restic snapshot on the laptop HDD. It retains 32 days and at least 32 successful snapshots, keeping deleted files recoverable for more than 30 days under the nightly schedule. `restore.sh` replaces live state and requires typing `RESTORE`.

## Version policy

The Compose file uses explicit image tags, currently Nextcloud `35.0.4-apache`, PostgreSQL `17.8-alpine`, and Redis `7.4.11-alpine`. Review upstream support and security releases before each update; edit the tags deliberately, then use the update script. Do not change Nextcloud major versions without reading the upgrade notes.

## Validation status

The repository can be inspected and Compose can be rendered on Windows with Docker Desktop. No Raspberry Pi, HDD, Tailscale setup or running services were available during preparation, so no Pi deployment or service behavior is claimed as tested.
