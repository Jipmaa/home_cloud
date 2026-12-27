# Nextcloud configuration

The official image keeps `config.php` in the `nextcloud_config` named volume mounted at `/var/www/html/config`. The initial admin account, database, Redis and trusted-domain settings are supplied through `.env` on first install.

Do not edit files inside the volume from Windows. On the Pi, use `docker compose exec -u www-data app php occ ...` for supported changes. Back up this directory with `scripts/backup.sh`; it contains instance secrets and must be protected like `.env`.

After changing the MagicDNS name, update `NEXTCLOUD_TRUSTED_DOMAINS` and the Nextcloud `trusted_domains` configuration as needed, then verify HTTPS proxy settings. Keep `OVERWRITEPROTOCOL=https` when using Tailscale Serve.
