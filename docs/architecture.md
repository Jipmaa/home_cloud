# Architecture

## Components and trust boundaries

```text
Windows client (Tailscale) -- private HTTPS / MagicDNS --> Raspberry Pi (native Tailscale Serve)
                                                       --> 127.0.0.1:8080 --> Nextcloud Apache
                                                                          |--> PostgreSQL 17
                                                                          `--> Redis 7
Nextcloud cron worker ----------------------------------------------------> shared Nextcloud volumes
USB HDD (EXT4, host-mounted) ---------------------------------------------> Nextcloud /var/www/html/data
Raspberry Pi Restic + SSH -- Tailscale/SFTP --> mobile Linux laptop HDD (encrypted repository)
```

The host publishes only `127.0.0.1:8080`. Tailscale Serve terminates HTTPS on the Pi and proxies to that loopback listener. Docker's `backend` network is marked `internal` and has no published database or Redis ports. Tailscale is not a container. Router port forwarding and Funnel are not used.

The second 2 TB HDD belongs to the mobile Linux laptop and is mounted on that laptop. A Pi-side nightly systemd timer pushes encrypted, deduplicated Restic snapshots to its SFTP service over Tailscale. The backup repository is separate from the primary Nextcloud HDD.

The official `nextcloud:<version>-apache` image is used for the web service and its matching cron worker. The cron worker shares the app's volumes and runs Nextcloud's scheduled jobs; backup stops it while taking the consistent snapshot. PostgreSQL is the durable metadata store; Redis handles file locking and distributed cache and is intentionally ephemeral. User files have a host bind mount whose Linux path is supplied after the HDD is mounted. Named volumes hold PostgreSQL and Nextcloud application/configuration state. The app and cron worker join the second bridge network for outbound access needed for app updates and normal integrations; the database and Redis stay on the internal network only.

## Lifecycle

`restart: unless-stopped` restarts services after boot. A Docker systemd pre-start guard checks the expected HDD UUID and data path before Docker is allowed to start those containers. Health checks gate initial Nextcloud startup on healthy PostgreSQL and Redis and report service state. Image tags are explicit; updates require review and a backup. Each Restic snapshot contains the database dump, Nextcloud configuration, custom apps/themes and data tree together, so restore uses one snapshot ID.

## Storage failure behavior

If the HDD is missing at startup, Docker may create the configured host directory on the Pi's SD card and Nextcloud may write there. Do not start the stack unless the expected HDD is mounted. Set `HDD_MOUNT_PATH` in `.env`; the health and backup scripts check that mount point. If the HDD disconnects while live, stop the stack promptly, reconnect and verify the mount before starting. Never copy or merge files produced on a fallback directory into the real data tree without a deliberate recovery plan.
