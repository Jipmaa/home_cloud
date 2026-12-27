# Maintenance

## Health and logs

```bash
./scripts/healthcheck.sh
docker compose ps
docker compose logs --tail=100 app db redis
```

The health script checks each container's Compose health state, PostgreSQL readiness, Redis response and Nextcloud `occ status`.

## Updates

Nextcloud and database images use explicit tags. Before updating, review upstream security releases, supported Nextcloud upgrade paths and the target image's ARM64 availability. Edit image tags in `docker-compose.yml` deliberately. Then run:

```bash
./scripts/update.sh
```

The script makes a complete backup first, pulls the configured tags, recreates services and checks health. A Nextcloud major upgrade may run a one-way database migration. Do not skip major versions or assume a downgrade is supported; restore the pre-update backup to roll back.

## Routine checks

- Confirm the HDD and backup destination mount sources after boot with `findmnt`.
- Check free space with `df -h` on the HDD, SD card and backup destination.
- Review `docker compose logs`, Tailscale status and Nextcloud admin warnings.
- Take backups before configuration changes and after important data changes; monitor backup completion and periodically rehearse restore.
- Keep Tailscale native on the host. Do not add a public reverse proxy or enable Funnel as a shortcut.

## Stop and restart

```bash
docker compose stop
docker compose start
./scripts/healthcheck.sh
```

Before removing containers or volumes, understand that `docker compose down -v` deletes named database/application volumes. It is not a routine restart command.
