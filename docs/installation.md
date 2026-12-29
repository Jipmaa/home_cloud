# Installation guide

For the full sequence from Windows preparation through the Pi, Tailscale, laptop backup target, UPS and acceptance checks, follow [the complete installation guide](guide-installation-complet.md). This page is the shorter Pi setup reference.

## Prepare from Windows

- Review the repository and keep `.env` out of source control. Use Docker Desktop only for `docker compose config` validation; the configured data mount path and Tailscale service are Pi-specific.
- Generate distinct random values, for example on PowerShell: `([Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)))`. Use a separate value for PostgreSQL, Redis and the Nextcloud admin account. Never paste secrets into Git or support logs.
- Replace the example MagicDNS name and, after physically mounting the HDD, set `HDD_MOUNT_PATH` and `NEXTCLOUD_DATA_PATH` to the actual Linux paths.

## Prepare Raspberry Pi OS

Install Raspberry Pi OS 64-bit, set a strong OS account password and apply updates. Install Docker Engine and the Compose plugin from [Docker's Debian instructions](https://docs.docker.com/engine/install/debian/) for the Pi OS release. Enable Docker and Tailscale at boot and confirm their services are enabled:

```bash
sudo systemctl enable --now docker
systemctl is-enabled docker
docker version
docker compose version
```

Do not expose OpenSSH on the home router. Remote shell administration will use Tailscale SSH and the policy in [tailscale.md](tailscale.md). The deployment user may be added to the `docker` group only if you accept that this grants root-equivalent control.

## Prepare the HDD

Follow [storage.md](storage.md) only after the HDD is physically available. Identify its device and UUID, format manually (formatting erases data), mount it by UUID, create a dedicated data directory and confirm it is mounted. Do not copy a Windows drive letter into the Linux bind path.

## Tailscale and HTTPS

Install Tailscale natively using [Tailscale's Linux instructions](https://tailscale.com/docs/install/linux), then ensure its daemon starts at boot and authenticate the Pi:

```bash
sudo systemctl enable --now tailscaled
sudo tailscale up
```

Enable [MagicDNS](https://tailscale.com/docs/features/magicdns) in the tailnet and record the Pi's full DNS name. Create the non-root `cloudadmin` Linux account for owner-only administration, then enable Tailscale SSH on the Pi with `sudo tailscale set --ssh`. Do not enable Funnel or router forwarding. Once Compose is running, configure [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) on the Pi:

```bash
sudo tailscale serve --bg http://127.0.0.1:8080
sudo tailscale serve status
```

Serve proxies HTTPS on the tailnet to the local HTTP listener. Confirm the endpoint is tailnet-only and has a valid certificate before entering credentials. Check the current Tailscale CLI docs if flags change.

From an owner device connected to the same tailnet, remote shell access is:

```bash
tailscale ssh cloudadmin@<Pi-MagicDNS-name>
```

The Pi must be powered, booted, connected to the internet and still authorized in the tailnet. The policy permits only the owner to reach this SSH service as `cloudadmin`; it does not permit root login.

## Power interruptions and automatic recovery

Raspberry Pi 5 boots when power is first connected. The bootloader option `WAIT_FOR_POWER_BUTTON` defaults to `0`; when it and `POWER_OFF_ON_HALT` are both set to `1`, the Pi can wait for a button press after power loss. Check the actual setting and test a full power-loss recovery after assembly. A UPS for the Pi and the external HDD/enclosure is recommended to ride through short outages and allow a clean shutdown during longer ones.

After setup, verify `systemctl is-enabled docker tailscaled`, `docker compose ps`, and `sudo tailscale serve status`. The existing Compose restart policies bring containers back when Docker starts, and the `--bg` Serve configuration resumes after reboot. The remote backup timer catches up after boot when it missed its scheduled time. These checks do not replace the required HDD startup safeguard in [storage.md](storage.md).

## Configure and launch

```bash
chmod +x scripts/*.sh
cp .env.example .env
chmod 600 .env
nano .env
sudo ./scripts/validate-env.sh
docker compose config
docker compose up -d
docker compose ps
sudo ./scripts/healthcheck.sh
```

Set `HDD_MOUNT_PATH`, `HDD_MOUNT_UUID` and `NEXTCLOUD_DATA_PATH` to the actual HDD mount, filesystem UUID and dedicated data subdirectory. Set `NEXTCLOUD_TRUSTED_DOMAINS` to the Pi's single MagicDNS name. Backup laptop values can wait until that laptop is available. `validate-env.sh` rejects incomplete, example and Windows paths. Install the Docker startup guard in [storage.md](storage.md), then run `scripts/check-storage-mount.sh` before startup.

The first initialization can take several minutes. Access `https://<Pi-MagicDNS-name>` via Tailscale Serve. On first setup, the admin account is created from `.env`. Confirm trusted domain, HTTPS and upload behavior. Do not make the instance public.

Compose pins the canonical hostname and HTTPS scheme for generated links. Nextcloud must trust only the actual IP address of the Tailscale Serve proxy as `trusted_proxies`; do not trust a whole private subnet. After first launch, inspect the proxy source seen inside the app container and set that exact address with `occ config:system:set trusted_proxies 0 --value=<proxy-IP>`. Then verify HTTPS login, share links and client-IP logging through Serve. This address depends on the real Docker/Tailscale network path and cannot be established from Windows.

All Compose containers use `restart: unless-stopped`, so Docker restarts them after a Pi reboot or Docker daemon restart unless they were deliberately stopped. The remote backup timer also uses `Persistent=true` and catches up after a missed schedule. Before relying on unattended recovery, complete the HDD-mount startup safeguard described in [storage.md](storage.md); without it, Docker could start Nextcloud while the HDD is absent.

## Reboot checks

```bash
mountpoint "$HDD_MOUNT_PATH"
findmnt -T "$NEXTCLOUD_DATA_PATH"
docker compose ps
sudo ./scripts/healthcheck.sh
tailscale status
sudo tailscale serve status
systemctl is-active docker tailscaled
```

Confirm mount source is the expected HDD and all containers report healthy before using Nextcloud.
