# Remote backup to the mobile Linux laptop

## Layout and behavior

The Raspberry Pi remains the original Nextcloud server. A dedicated Linux laptop with its own 2 TB HDD is the remote backup target. The Pi initiates one nightly backup over the Tailscale network using OpenSSH/SFTP. The target does not need Docker or a database server; the backup repository is an encrypted Restic repository on its mounted HDD.

One Restic snapshot contains the Pi's Nextcloud data directory, a PostgreSQL custom-format dump, config, custom apps, themes and a manifest of Nextcloud/PostgreSQL versions. The backup script stops the Nextcloud cron worker and enables maintenance mode while it captures these sources, then returns Nextcloud to service before applying Restic retention. The first 2 TB seed and later large changes can take a long time; plan for maintenance-mode downtime during each backup.

The repository is encrypted by Restic and also transported over SSH. Restic deduplicates unchanged data between snapshots. Its repository password is required for recovery: keep a separate copy in a password manager or another safe location, never only on the Pi or inside the repository.

## Deletion retention

The script keeps snapshots within 32 days and at least the last 32 successful snapshots. With one successful nightly run, this gives a buffer beyond 30 days: a file that disappears from the original remains available in earlier remote snapshots for more than 30 days. This is snapshot retention, not an immediately synchronized trash folder.

When the laptop is offline, its last successful snapshot stays unchanged. After it reconnects, a new backup captures the current state and the previous snapshot remains among the 32 successful snapshots. The 30-day guarantee therefore depends on the laptop HDD being online and mounted during backup windows; missed backups are logged/retried but cannot create a current copy while the target is unreachable.

Restic removes old snapshot references after the retention window. `--prune` then frees repository blocks that no retained snapshot needs. Pruning can take time and may use substantial network and disk I/O. Monitor completion and free space.

## Capacity

Two nominal 2 TB disks do not guarantee that the remote drive can retain the complete source plus file versions. Usable capacity is lower than the label capacity, and deleted/changed files remain in older snapshots. Keep the source well below the remote drive's usable capacity, monitor `restic stats` and disk free space, and reconsider a larger backup disk if the library approaches the target limit.

## Prepare the laptop when available

The Linux distribution is not chosen yet, so package commands are intentionally deferred. The target will need:

1. Native Tailscale, joined to the same tailnet as the Pi, with a stable MagicDNS name.
2. OpenSSH server/SFTP enabled and reachable only through the tailnet. Do not forward SSH from the router.
3. The 2 TB HDD mounted by UUID at a path chosen after installation. Keep the laptop awake and the disk mounted during the nightly backup window.
4. A dedicated, non-root `nextcloud-backup` account with write access to one repository directory on that HDD. It needs a regular shell for the script's mount check and the SFTP subsystem for Restic. It must not have sudo or access to the Nextcloud Docker socket.
5. A tailnet ACL/grant allowing only the Pi to reach the laptop's SSH port. Other devices should not receive access to the backup account.

After selecting the distribution, follow its official package instructions for Tailscale, OpenSSH and the Pi-side Restic binary. The target does not need Restic installed when the Pi uses the SFTP backend.

## Prepare the Pi after the target exists

Set `.env` values for `BACKUP_REMOTE_HOST`, `BACKUP_REMOTE_USER`, `BACKUP_REMOTE_HDD_MOUNT_PATH`, `BACKUP_REMOTE_REPOSITORY_PATH`, `RESTIC_PASSWORD_FILE` and `BACKUP_STAGING_DIR`. Set `BACKUP_REMOTE_REPOSITORY_PATH` inside the mounted laptop HDD. The script refuses to run if either configured HDD mount point is absent.

Create the repository password file on the Pi and keep a separate copy in a password manager:

```bash
sudo install -d -o root -g root -m 700 /etc/nextcloud-pi
sudo sh -c 'umask 077; openssl rand -hex 32 > /etc/nextcloud-pi/restic-password'
sudo chmod 600 /etc/nextcloud-pi/restic-password
```

On the Pi, create a dedicated unattended SSH key owned by root because the systemd backup service runs as root. Put only its public key in the laptop account's `authorized_keys`, prefixed with OpenSSH's `restrict` option to disable forwarding, agent forwarding, X11 and PTY access. This key still needs to run the backup script's simple remote `mountpoint`, `test` and `df` checks and the Restic SFTP subsystem; do not add a forced command unless those checks and SFTP are redesigned together. Pin and verify the laptop's SSH host key in `/root/.ssh/known_hosts`; set the matching `IdentityFile`, `IdentitiesOnly yes`, `BatchMode yes` and `StrictHostKeyChecking yes` in root's SSH config. Keep the private key and Restic password out of Git.

Create the remote repository directory on the laptop HDD and grant the backup account access. Start a root shell on the Pi, change to the project directory, and initialize the encrypted repository once:

```bash
sudo -i
cd /path/to/Nextcloud-Pi
set -a
source .env
set +a
export RESTIC_REPOSITORY="sftp:${BACKUP_REMOTE_USER}@${BACKUP_REMOTE_HOST}:${BACKUP_REMOTE_REPOSITORY_PATH}"
export RESTIC_PASSWORD_FILE
restic init
exit
```

Do not run `restic init` on an existing repository. The nightly script checks the remote HDD mount, SSH connection and initialized repository before putting Nextcloud into maintenance mode.

## Nightly schedule on Raspberry Pi OS

Run one manual backup and confirm a snapshot appears before enabling automation:

```bash
sudo ./scripts/backup.sh
```

The repository includes systemd service/timer templates in `systemd/`. Replace `/REPLACE_WITH_PROJECT_PATH` in the service file with the real project path on the Pi, then install and enable the units:

```bash
sudo cp systemd/nextcloud-remote-backup.service systemd/nextcloud-remote-backup.timer /etc/systemd/system/
sudoedit /etc/systemd/system/nextcloud-remote-backup.service
sudo systemd-analyze verify /etc/systemd/system/nextcloud-remote-backup.service /etc/systemd/system/nextcloud-remote-backup.timer
sudo systemctl daemon-reload
sudo systemctl enable --now nextcloud-remote-backup.timer
systemctl list-timers nextcloud-remote-backup.timer
```

The timer is set for about 03:15 local time and uses `Persistent=true` to catch a run missed while the Pi was powered off. If the laptop is offline or its HDD is unmounted, the service fails safely and retries after 15 minutes until it succeeds or is stopped. Check runs with:

```bash
sudo systemctl status nextcloud-remote-backup.timer nextcloud-remote-backup.service
sudo journalctl -u nextcloud-remote-backup.service
```

The laptop must remain powered, awake, connected to Tailscale and have its HDD mounted for a backup to complete.

Set the laptop's timezone to `Europe/Paris` after choosing its Linux distribution. Before installation, confirm the timer's next event with `systemd-analyze calendar '*-*-* 03:15:00'` and `systemctl list-timers`; systemd uses the host's configured local timezone for this timer. No notification is sent on failure today, so review the journal and newest Restic snapshot during routine maintenance. Consider a separate monitoring alert once the laptop platform and notification destination are known.

## First seed and recovery

The first transfer includes the complete current Nextcloud data tree and may take many hours. Do not rely on the remote copy until the first snapshot completes and a sample restore has been rehearsed. If both machines can be placed on the same trusted local network for the first seed, transfer speed may improve; Tailscale still provides the same SSH path.

To inspect snapshots, open a root shell on the Pi, change to the project directory, and load the repository environment as in the initialization example. Then run `restic snapshots --tag nextcloud` or `restic stats` and exit the root shell when finished.

Restore a chosen snapshot with `sudo ./scripts/restore.sh <snapshot-id>` after verifying both HDD mounts and the Nextcloud image version. The script asks for the literal word `RESTORE` before replacing live state. Test restoration before the cloud holds irreplaceable family photos.

For a single deleted file, use `restic find` to locate its path in a retained snapshot, then `restic dump SNAPSHOT_ID /absolute/path/from/the-snapshot > /safe/restore/location`. Restore it outside the live Nextcloud data directory first; review it, then upload it through Nextcloud.
