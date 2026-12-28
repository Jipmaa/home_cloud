# Outage and replacement procedures

These are operator procedures for hardware that has not been acquired yet. The exact mount UUIDs, hostnames, UPS model and Linux package commands must be filled in after installation.

## Recovery after a power outage

1. Restore mains power and allow the Pi to boot. If the Pi does not boot automatically, check the Raspberry Pi 5 bootloader's `WAIT_FOR_POWER_BUTTON` and `POWER_OFF_ON_HALT` settings and the UPS output-restart setting.
2. From an owner device on the tailnet, try `tailscale ssh cloudadmin@<Pi-MagicDNS-name>`. If the home router/ONT lost power or the Pi is still booting, wait and retry; remote access requires both the Pi and internet path to be online.
3. Check `systemctl is-active tailscaled docker`, then run `sudo ./scripts/check-storage-mount.sh` from the project directory. It must report the configured HDD UUID and correct data path.
4. If the Docker storage guard blocked Docker, inspect the mount with `findmnt`, correct the HDD mount/UUID, then run `sudo systemctl restart docker`. Do not bypass the guard by manually starting containers against an unmounted path.
5. Run `docker compose ps`, `sudo ./scripts/healthcheck.sh`, `sudo tailscale serve status`, and check `systemctl list-timers nextcloud-remote-backup.timer`. Review `journalctl -u nextcloud-remote-backup.service` for any missed or failed backup.
6. If the mount or filesystem reports errors, leave Nextcloud stopped and preserve the disk for diagnosis. Do not run repair tools on a mounted filesystem or format the drive to make the service start.

## Replace the Pi HDD

1. Stop the Compose stack and identify the replacement drive by model, serial and capacity. Formatting is destructive; verify the target carefully.
2. Format and mount the new filesystem, set its UUID in `/etc/fstab` and `.env`, update `HDD_MOUNT_UUID`, then create `NEXTCLOUD_DATA_PATH` on that mount.
3. Update the Docker systemd drop-in path only if the project path changed. Run `sudo ./scripts/validate-env.sh` and `sudo ./scripts/check-storage-mount.sh` before starting Docker.
4. Configure `.env` with the exact `NEXTCLOUD_IMAGE` recorded in the chosen Restic snapshot. Run `sudo ./scripts/restore.sh <snapshot-id>`; the script checks Nextcloud image and PostgreSQL major-version compatibility before replacing live state.
5. Run the health and HTTPS checks, sign in, open representative files, and verify the restored accounts and shares before resuming uploads.

## Replace the backup laptop or its HDD

- If the laptop fails but its HDD and Restic repository are intact, mount the disk on the replacement laptop at the configured path, restore the restricted backup account, Tailscale and SSH service, then verify the pinned SSH host key and `restic snapshots` from the Pi.
- If the backup HDD fails, the Pi remains the source copy, but snapshot history on that laptop is lost. Replace and mount the drive, initialize a new Restic repository only after checking no existing repository is being overwritten, and complete a new seed before relying on remote history again.
- The current design has two live copies (Pi and laptop), not an offline or immutable third copy. For irreplaceable photos, plan a separate offline copy and periodically test its restore.

## Restore drill

Before relying on the backup, restore one snapshot to a disposable Pi or isolated test host with separate storage and a separate Compose project. Do not point the drill at production volumes. Verify the snapshot manifest and image versions, database restore, `occ status`, custom apps/themes, file ownership (UID/GID 33), `.ocdata`, representative photo downloads and upload, HTTPS URLs, and the resulting health checks. Record the snapshot ID and any manual steps, then remove only the disposable test resources.

Repeat a restore drill after major Nextcloud or PostgreSQL upgrades and at least annually. `restic check` and `restic stats` help inspect the repository, but only a successful restore demonstrates recoverability.

The restore script currently accepts snapshots that contain its manifest and config, custom-app and theme archives. Older snapshots from before these files were added need a manually planned migration or an older restore procedure; do not assume they can be passed to the current script.

## Account and secret changes

- If a family member loses a device or leaves the household, revoke the Tailscale device/user first, then disable or reset the corresponding Nextcloud account and review its shares. Preserve or delete its files deliberately; account removal is not a backup policy.
- Rotate the Nextcloud administrator password with supported `occ`/Nextcloud account tools. PostgreSQL and Redis credentials require coordinated service configuration and database/Redis password changes; do not just edit `.env` on a live instance.
- To rotate the Pi-to-laptop SSH key, add the new public key on the laptop, verify one backup, then remove the old key. Keep host-key checking enabled and update the pinned host key only after verifying a legitimate laptop replacement.
- Restic repository passwords can be changed with `restic key passwd` while the repository is accessible. Keep the new recovery secret in the password manager and verify a snapshot read before retiring the old password.
