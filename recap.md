# Project recap and requirements

## 1. Goal and current status

Build a private Nextcloud home cloud for one household. Family photos are the primary content; ordinary personal and shared files are also expected.

The Raspberry Pi 5 and its 2 TB USB HDD have not been acquired yet. The future remote backup laptop and its separate 2 TB HDD are also not currently available. The laptop will run Linux, but its distribution is undecided. Prepare the project on Windows without claiming that either server or disk has been installed or tested.

## 2. Primary Nextcloud server

- Hardware: Raspberry Pi 5, Raspberry Pi OS 64-bit, and a 2 TB USB HDD.
- Runtime: Docker Engine and Docker Compose on Raspberry Pi OS.
- Containers: official ARM64-compatible Nextcloud Apache image, PostgreSQL, Redis, and the matching Nextcloud cron worker.
- Current explicit image tags: `nextcloud:35.0.4-apache`, `postgres:17.8-alpine`, and `redis:7.4.11-alpine`. Review security releases, ARM64 availability, and supported upgrade paths before changing tags. Do not use `latest` in production.
- PostgreSQL and Redis have no published host ports. They stay on the private Docker backend network. Only Nextcloud and its cron worker receive outbound network access.
- Services use `restart: unless-stopped`. PostgreSQL, Redis and Nextcloud have health checks; Nextcloud waits for healthy database and Redis services. Docker logs are size-rotated. A Docker systemd pre-start guard template checks the HDD UUID and data path before Docker starts; it must be installed with the actual project path on the Pi.
- Nextcloud binds to `127.0.0.1:8080` on the Pi. Tailscale runs natively on Raspberry Pi OS, not in Docker. Tailscale Serve provides private HTTPS through MagicDNS.
- Do not configure router port forwarding, Tailscale Funnel, or a public Nextcloud endpoint.
- Nextcloud application/configuration and PostgreSQL use named Docker volumes. User data is stored separately on the Pi HDD.
- Upload limits are configured to 10 GiB at both PHP and Apache layers. Nextcloud handles image previews with its default providers; do not enable video preview providers or extra codecs without reviewing resource use and security.

## 3. Pi HDD requirements

- Use EXT4 for the Pi HDD. Identify the physical disk by model, serial, size, and stable device ID before partitioning or formatting.
- Formatting is destructive and must always be performed manually after verifying the selected device. No script may format a disk.
- Mount the disk persistently by UUID in `/etc/fstab` and choose the Linux mount point only after the hardware is available.
- Set `HDD_MOUNT_PATH` and `NEXTCLOUD_DATA_PATH` in `.env` only after mounting the actual disk. The data directory must be under the configured mount point and owned by the Nextcloud web-server UID/GID.
- Check the mount source before starting Docker. If the HDD is missing or disconnects, stop Nextcloud; do not allow writes to a fallback directory on the Pi system disk.

## 4. Household photo and file use

- Give each family member an individual everyday Nextcloud account. Keep the administrator account for maintenance.
- Set per-user quotas while leaving free space for growth, previews, database data, and retained backups.
- Configure mobile camera upload separately for each person's account. Test a small upload and verify it from another device before removing originals from a phone.
- Use explicit folder/album sharing for household photos. Keep private camera uploads private until their owner chooses to share them.
- Devices that need remote access must join the authorized Tailscale network.
- Keep the cron worker running so Nextcloud background jobs run regularly.
- A large initial photo upload and first backup may take a long time. Plan for Pi CPU, HDD capacity, network throughput, and backup maintenance-mode downtime.

## 5. Mobile laptop as remote backup target

- The laptop is a backup target, not a second live Nextcloud instance in the current design.
- It has its own 2 TB HDD, mounted on the laptop at a path selected after the hardware and Linux distribution are known.
- Both the Pi and laptop join the same Tailscale network. The Pi initiates the nightly connection to the laptop using OpenSSH/SFTP over Tailscale MagicDNS.
- Do not expose SSH publicly or forward router ports. Use a dedicated non-root backup account on the laptop, with access limited to its Restic repository directory and no `sudo` or Docker access.
- The laptop must be powered on, awake, connected to Tailscale, and have its HDD mounted for backups to complete. If it is offline, the Pi's systemd service retries every 15 minutes. No new remote copy can be made while the target is unreachable.
- The Linux distribution is undecided, so laptop package-install instructions must wait until it is chosen. Do not assume a Linux device name or mount path.

## 6. Backup and deletion-retention requirements

- Use an encrypted, deduplicated Restic repository on the laptop HDD, accessed through SFTP/SSH on Tailscale. Restic runs on the Pi; the laptop needs an SSH/SFTP server but does not need Docker or PostgreSQL.
- Each Restic snapshot must include the Pi's complete Nextcloud data directory, a PostgreSQL custom-format dump, Nextcloud config, custom apps and themes archives, plus an application/database version manifest from the same backup point.
- The backup script stops the Nextcloud cron worker and enables maintenance mode while it captures those sources, then returns Nextcloud to service before pruning. Nextcloud is unavailable for the backup duration. The first full seed and large change sets can take hours.
- A Pi-side systemd timer schedules the backup nightly at about 03:15 local time. `Persistent=true` catches up if the Pi missed the timer while powered off. The service retries failed attempts every 15 minutes and records them in the systemd journal.
- Retain snapshots from the last 32 days and at least the last 32 successful snapshots. With a nightly schedule this keeps deleted or changed files recoverable for more than 30 days. This is snapshot-based recovery, not an immediately synchronized trash folder.
- If the laptop is offline, its last successful snapshot remains unchanged. When it reconnects, retain that previous snapshot while creating the next current-state snapshot.
- Require both Pi and laptop HDD mount checks before backup. Refuse to write the Restic repository if the laptop HDD is not mounted at the configured path.
- Check the configured Pi HDD filesystem UUID and `.ocdata`, plus minimum free space on the source, remote target and local staging filesystem.
- Keep bounded operational reports in the persistent systemd journal: periodic service/HTTPS/HDD/Tailscale/request health and daily aggregate Nextcloud file activity by MIME type. Never add names, paths, account IDs, IPs or Tailscale peer identities to those summary reports.
- Run Restic pruning only after the new backup succeeds. Monitor free space and Restic repository statistics. Schedule integrity checks and review the systemd journal; automated notifications are not configured.
- Two nominal 2 TB drives do not guarantee capacity for a full source plus 30 days of changed/deleted file versions. Keep substantial headroom and consider a larger target if the photo library approaches the laptop HDD's usable capacity.
- Keep the Restic password outside Git in a root-readable file and keep a separate recovery copy in a password manager. Keep the dedicated SSH private key outside Git and pin the laptop SSH host key.
- Restore a selected snapshot only after checking both HDD mounts, exact Nextcloud image and compatible PostgreSQL major version. Require typing `RESTORE` before replacing live state. Rehearse recovery before storing irreplaceable family photos. Current restore requires the version manifest and config/apps/themes archives, so older snapshots need a separately planned procedure.
- The update script requires a successful remote backup before pulling configured image tags, recreating services, and checking health. The health script checks the Pi HDD mount, container health, PostgreSQL, Redis, Nextcloud status, and cron process.

## 7. Secrets and security

- `.env` must remain ignored by Git. Never commit actual PostgreSQL, Redis, admin, SSH, or Restic credentials.
- The existing Windows `.env` is local configuration and must not be copied blindly to the Pi or included in commits.
- Generate unique high-entropy values for PostgreSQL, Redis, and the Nextcloud admin account. Store credentials in a password manager.
- Apply and maintain `tailscale/policy.hujson`; its embedded general and SSH tests must pass before Tailscale accepts a policy update. Confirm `group:famille` contains only family accounts and excludes the owner, whose privileges are separate.
- Enable Tailscale device approval and personally approve every new device. If user/group synchronization is not enabled, also enable user approval. Keep yourself as the only tailnet Owner/Admin; policy JSON does not change account roles.
- Family users reach Nextcloud through private HTTPS on Tailscale Serve (TCP 443). Taildrop is only for each user's own personal devices; it cannot send to the tagged Pi, so family photo uploads go through Nextcloud.
- Docker's `restart: unless-stopped` restarts the existing Compose containers after boot; the enabled Tailscale daemon returns for owner-only remote SSH (`cloudadmin`) and private Nextcloud access. Tailscale Serve must be configured with `--bg` to resume after reboot. Install the provided Docker systemd pre-start HDD UUID/mount check with the actual Pi path before relying on unattended startup. Use a monitored UPS for the Pi and HDD, then test graceful low-battery shutdown and cold power-loss recovery after the hardware is assembled.
- Restrict the Pi-to-laptop backup connection to SSH/SFTP over Tailscale, using `tag:nextcloud` to `tag:backup` on TCP 22 only.
- Do not give future MCP clients root, the Docker socket, unrestricted shell access, or blanket access to all Tailscale machines.
- Backups are sensitive family data even though the Restic repository is encrypted. Protect keys and credentials and periodically verify the repository and a restore.

## 8. Future Claude Desktop/MCP work

- Do not install any MCP server as part of the current deployment.
- Reassess Nextcloud's official Context Agent as the first-party MCP candidate. It requires AppAPI and has a broader tool surface than file-only WebDAV; use a separate least-privilege Nextcloud account.
- WebDAV is the protocol option for a future file connector. Check maintenance status, Windows Claude Desktop compatibility, transport support, folder scoping, and write safeguards before adopting a third-party adapter.
- Keep Nextcloud and Tailscale/SSH integrations separate. Any future machine-admin connector must use individually authorized non-root accounts and an allowlist of commands; do not provide general shell or root access.

## 9. Project files and implementation

The repository includes:

- `docker-compose.yml`, `.env.example`, `.gitignore`, `README.md`, and `config/README.md`.
- `scripts/backup.sh`, `scripts/restore.sh`, `scripts/update.sh`, `scripts/healthcheck.sh`, environment validation and HDD mount checks with a shared maintenance lock.
- `systemd/nextcloud-remote-backup.service` and `.timer` templates for nightly Pi backups.
- `docs/guide-installation-complet.md`, `docs/architecture.md`, `docs/installation.md`, `docs/storage.md`, `docs/ups.md`, `docs/recovery.md`, `docs/troubleshooting.md`, `docs/security.md`, `docs/tailscale.md`, `docs/backup.md`, `docs/remote-backup.md`, `docs/maintenance.md`, and `docs/family-usage.md`.
- `tailscale/policy.hujson` with default-deny grants and built-in general and SSH policy tests.
- `mcp/README.md` describing future integrations without installing them.

## 10. Validation and outstanding work

On Windows, validate Compose with:

```powershell
docker compose --env-file .env.example config -q
```

Check Bash parsing with Git Bash:

```powershell
& 'C:\Program Files\Git\bin\bash.exe' -n scripts/backup.sh scripts/restore.sh scripts/update.sh scripts/healthcheck.sh
```

When the Pi arrives, install Raspberry Pi OS 64-bit, Docker/Compose and native Tailscale; physically identify, format, mount, and permission its HDD; choose actual `.env` paths and secrets; configure the laptop and its Linux distribution; establish SSH/Tailscale ACLs; initialize Restic; run and verify a first backup; install the systemd timer; and rehearse a restore. Do not claim Pi, HDD, remote-laptop, or service tests until those devices are available and the operations have actually run.
