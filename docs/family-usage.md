# Family use: photos and files

This instance is intended for a small household, with photos as the main content and ordinary documents alongside them. The existing Nextcloud, PostgreSQL, Redis and cron services support that use without adding a separate photo service.

## Accounts and sharing

- Create a separate everyday account for each person. Keep the administrator account for maintenance and do not share its password for routine uploads.
- Set a storage quota per account after estimating the household's expected growth. Leave free capacity for incoming uploads, previews, database growth and maintenance; do not allocate the full HDD capacity across quotas.
- Use explicit Nextcloud folder or album sharing for household photos. Choose named recipients and review sharing permissions periodically. Keep private camera uploads in each person's own account unless they choose to share them.
- Each phone or computer that needs remote access must join the authorized Tailscale network. No public Nextcloud endpoint is configured.

## Photo upload workflow

Use the Nextcloud mobile app and enable its camera upload for the intended photo folders. Configure each phone separately with its owner's account, choose whether videos are included, and test a small batch over Wi-Fi before enabling a large existing library. Keep the originals on the phone until the upload has completed and a few files have been opened from another device.

For computers, use the Nextcloud desktop client or web interface for normal file uploads. `PHP_UPLOAD_LIMIT` and Apache's request body limit are both set to 10 GiB; large transfers still depend on the client, connection stability and Pi resources. Avoid bulk uploads over a weak mobile connection.

## Previews and performance

Nextcloud generates image previews for its file and photo views. Initial browsing of a large library can create previews and use CPU, memory and disk space on the Pi. Keep the scheduled cron worker running and allow the first preview generation to finish. The default preview providers cover image files; video preview providers and extra codecs are not enabled in this deployment. Add them only after a deliberate performance and security review.

Store the originals on the HDD. The database, app configuration and preview/app data also consume space, so monitor free space on both the HDD and the Pi's system disk. Do not treat previews as the only copy of any image.

## Backups for a growing library

The provided backup archives the full user data directory, including photo originals and generated preview files. A first backup of a large photo library may take hours and requires Nextcloud maintenance mode for the duration, so family members cannot use the service during that run. Schedule it for a quiet time and confirm the independent destination has enough capacity. Keep another copy off the Pi and periodically verify a restore.

The nightly remote backup in [remote-backup.md](remote-backup.md) includes the originals, previews, config and matching PostgreSQL dump in each snapshot. A large first backup may take hours, so schedule it when the household is unlikely to need Nextcloud.

## References

- [Nextcloud mobile app and auto upload](https://docs.nextcloud.com/server/stable/Nextcloud_User_Manual.pdf)
- [Nextcloud preview configuration](https://docs.nextcloud.com/server/stable/admin_manual/configuration_files/previews_configuration.html)
- [Official Nextcloud Docker image configuration](https://github.com/nextcloud/docker)
