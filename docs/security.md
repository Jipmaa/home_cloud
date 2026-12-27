# Security

## Network access

The app publishes only `127.0.0.1:8080` on the Pi. PostgreSQL and Redis have no host ports and share only Compose's internal network. The app alone joins a second bridge network for outbound access. Install Tailscale directly on Raspberry Pi OS, use MagicDNS, and configure Tailscale Serve for private HTTPS to loopback. Keep Funnel disabled and do not forward ports on the home router. Apply the tested policy in [`tailscale.md`](tailscale.md): family access to the Pi is limited to HTTPS, and SSH is owner-only.

Tailscale Serve provides HTTPS for tailnet clients; use its current official instructions and validate that the endpoint is private. Keep Nextcloud's trusted domain restricted to the Pi's MagicDNS name and keep `OVERWRITEPROTOCOL=https` when accessing through Serve.

## Credentials and host access

- Keep `.env`, Nextcloud `config.php`, database dumps and backup archives private. `.env` is ignored by Git; check `git status --ignored` and never paste it into logs or issue reports.
- Generate unique high-entropy PostgreSQL, Redis and Nextcloud admin passwords. Use a password manager. Rotate credentials using documented service-specific procedures, not by casually editing a live database password.
- Use a separate Nextcloud account/app password for future automation, with only the files and capabilities it needs. Revoke it when no longer used.
- Restrict SSH to named administrators and Tailscale access. Do not give future MCP clients root, the Docker socket, unrestricted shell, or blanket access to all tailnet machines.
- Keep Raspberry Pi OS, Docker and images updated. Review Nextcloud advisories and preserve verified backups before upgrades.

## Backup independence

The mobile laptop HDD is a separate backup target. The Pi initiates SFTP over Tailscale; do not forward SSH publicly. Use a dedicated non-root account on the laptop, an SSH key dedicated to this path, and ACLs that permit only the Pi to reach laptop SSH. The laptop account must not have sudo or access to the Pi's Docker socket.

Restic encrypts data before sending it, protecting the laptop's repository if the portable computer or HDD is lost. Keep the repository password in a separately protected password manager or recovery record. Keep the only live copy of the SSH key and password outside Git and restrict their file permissions. Test recovery before relying on the backup.
