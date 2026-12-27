# Backup and restore

## Backup contents and consistency

`scripts/backup.sh` stops the Nextcloud cron worker, enables maintenance mode, creates a PostgreSQL custom-format dump, archives the Nextcloud config volume and archives all user data from the HDD, then exits maintenance mode and restarts cron. The three data sets are timestamped together and checksummed. Nextcloud remains unavailable for the full backup duration; with a large family photo library, schedule the run during a quiet period. Keep the destination on independent storage configured with `BACKUP_DIR`; the backup includes sensitive configuration and user content.

Set `.env` `BACKUP_DIR` to a mounted separate disk or a secure destination path. Confirm that destination is mounted before backup. The script verifies the configured HDD mount point and `.ocdata` marker, but cannot establish that the configured backup path is on a different physical device; verify it with `findmnt -T "$BACKUP_DIR"`.

Run:

```bash
./scripts/backup.sh
```

If the script fails, read its output and check whether maintenance mode was disabled. Verify the archive checksums and copy completed backups to a second independent location. Do not treat RAID or the same HDD as an independent backup.

## Restore

Restore replaces the live database, config and user data. First confirm the target Pi uses compatible image versions and the HDD is mounted at the intended path. Preserve the current state separately if there is any chance it is useful. Then run:

```bash
./scripts/restore.sh "$BACKUP_DIR/YYYYMMDDTHHMMSSZ"
```

The script validates files and checksums, requires typing `RESTORE`, stops the web service and replaces state. Restore all three archives from the same timestamp. Afterward review `docker compose logs app db`, run `./scripts/healthcheck.sh`, sign in, inspect representative files and confirm Nextcloud background jobs. Recovery should be rehearsed before this system holds irreplaceable data.

The current script assumes a healthy PostgreSQL container and a mounted HDD with the target Nextcloud data directory present. It does not repair a damaged filesystem, reinstall Docker or recover an unmounted disk. For disaster recovery from a blank data disk, recreate and mount the filesystem first, create the data directory with the documented permissions, then restore; the script verifies the configured mount point and the restored archive supplies `.ocdata`.
