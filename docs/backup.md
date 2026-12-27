# Backup and restore

## Nightly remote backup

The Raspberry Pi sends one encrypted Restic snapshot to the mobile Linux laptop over SFTP/SSH on Tailscale. Each snapshot contains the Nextcloud HDD data, a PostgreSQL dump and a Nextcloud config archive, so these pieces are recoverable from the same point in time. See [remote-backup.md](remote-backup.md) for laptop setup, SSH access, the nightly systemd timer and retention details.

The scheduled backup keeps Nextcloud in maintenance mode while it captures the snapshot. The service is unavailable during the run, which can take hours for the initial 2 TB seed or a large change set. Keep the laptop awake and its HDD mounted for the nightly window. Failures are retried every 15 minutes by systemd and recorded in the journal.

Restic encrypts the repository. Protect the password file on the Pi and keep a separate recovery copy in a password manager. The backup SSH private key and all credentials stay outside Git.

## Retention and space

The configured policy keeps snapshots from the last 32 days and at least 32 successful snapshots. Deleted or changed source files remain recoverable in the previous snapshots for longer than 30 days under the nightly schedule. When the laptop is unreachable, no new snapshot is made; after it reconnects, its last successful snapshot is still retained while the next run captures the current state.

The two drives have the same nominal capacity, so the remote disk needs room for the current full data set plus retained changed/deleted versions, database dumps and configuration. Check capacity regularly and plan a larger target if usage approaches the usable space of the remote HDD.

## Restore

Open a root shell on the Pi, load the Restic repository settings as described in [remote-backup.md](remote-backup.md), then list available backups:

```bash
restic snapshots --tag nextcloud
```

Restore the newest snapshot, or pass a snapshot ID:

```bash
sudo ./scripts/restore.sh
sudo ./scripts/restore.sh SNAPSHOT_ID
```

The script checks both HDD mount points, reads and validates the database/config backups, then requires typing `RESTORE`. It stops the web and cron services, restores user data and config, recreates the PostgreSQL database, and starts the services again. Restoration replaces live state; select the right snapshot and confirm the Pi's Nextcloud image version is compatible before continuing.

After restore, run `sudo ./scripts/healthcheck.sh`, inspect `docker compose logs app db`, sign in, and open representative photos and files. Rehearse restore before relying on these backups. Restic's encrypted repository password is required.
