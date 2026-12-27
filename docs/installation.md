# Installation guide

## Prepare from Windows

- Review the repository and keep `.env` out of source control. Use Docker Desktop only for `docker compose config` validation; the configured data mount path and Tailscale service are Pi-specific.
- Generate distinct random values, for example on PowerShell: `([Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)))`. Use a separate value for PostgreSQL, Redis and the Nextcloud admin account. Never paste secrets into Git or support logs.
- Replace the example MagicDNS name and, after physically mounting the HDD, set `HDD_MOUNT_PATH` and `NEXTCLOUD_DATA_PATH` to the actual Linux paths.

## Prepare Raspberry Pi OS

Install Raspberry Pi OS 64-bit, set a strong OS account password, apply updates, and enable SSH only if needed. Install Docker Engine and the Compose plugin from [Docker's Debian instructions](https://docs.docker.com/engine/install/debian/) for the Pi OS release. Confirm `docker version` and `docker compose version`. Add the deployment user to the `docker` group only if you accept that group membership grants root-equivalent control.

## Prepare the HDD

Follow [storage.md](storage.md) only after the HDD is physically available. Identify its device and UUID, format manually (formatting erases data), mount it by UUID, create a dedicated data directory and confirm it is mounted. Do not copy a Windows drive letter into the Linux bind path.

## Tailscale and HTTPS

Install Tailscale natively using [Tailscale's Linux instructions](https://tailscale.com/docs/install/linux), authenticate the Pi with `sudo tailscale up`, enable [MagicDNS](https://tailscale.com/docs/features/magicdns) in the tailnet, and record its full DNS name. Do not enable Funnel or router forwarding. Once Compose is running, configure [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) on the Pi:

```bash
sudo tailscale serve --bg http://127.0.0.1:8080
sudo tailscale serve status
```

Serve proxies HTTPS on the tailnet to the local HTTP listener. Confirm the endpoint is tailnet-only and has a valid certificate before entering credentials. Check the current Tailscale CLI docs if flags change.

## Configure and launch

```bash
chmod +x scripts/*.sh
cp .env.example .env
chmod 600 .env
nano .env
docker compose config
docker compose up -d
docker compose ps
sudo ./scripts/healthcheck.sh
```

Set `HDD_MOUNT_PATH` to the filesystem mount point and `NEXTCLOUD_DATA_PATH` to its dedicated Nextcloud subdirectory. Set `NEXTCLOUD_TRUSTED_DOMAINS` to the Pi's MagicDNS name and complete the remote laptop settings described in [remote-backup.md](remote-backup.md). Before `up`, verify `mountpoint "$HDD_MOUNT_PATH"` and `findmnt -T "$NEXTCLOUD_DATA_PATH"` report the expected HDD. The health script checks that the configured HDD mount point is mounted before reporting the stack healthy.

The first initialization can take several minutes. Access `https://<Pi-MagicDNS-name>` via Tailscale Serve. On first setup, the admin account is created from `.env`. Confirm trusted domain, HTTPS and upload behavior. Do not make the instance public.

## Reboot checks

```bash
mountpoint "$HDD_MOUNT_PATH"
findmnt -T "$NEXTCLOUD_DATA_PATH"
docker compose ps
sudo ./scripts/healthcheck.sh
tailscale status
```

Confirm mount source is the expected HDD and all containers report healthy before using Nextcloud.
