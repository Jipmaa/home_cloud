# HDD storage preparation

This procedure must wait until the physical 2 TB USB HDD is available. The project does not assume a Linux device name or mount path. The examples below are templates: replace `/dev/disk/by-id/REPLACE_ME` and `/srv/nextcloud-hdd` only after identifying the correct device.

> **DATA LOSS WARNING:** partitioning and formatting destroy existing data on the selected device. Verify the device model, serial, capacity and current contents before running any write command. These steps are manual; no project script formats disks.

## Identify the device

Connect the HDD and inspect:

```bash
lsblk -o NAME,PATH,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS
sudo blkid
ls -l /dev/disk/by-id/
```

Use the stable by-id path to identify the physical disk. Do not select the Pi boot disk or a partition containing needed files. Unmount existing partitions before changing them. If in doubt, stop and inspect the serial/model against the enclosure label.

## Partition and format (manual, destructive)

After confirming the correct whole-disk device, create one GPT partition with `fdisk` or `parted`, then format the resulting partition as ext4. Example command forms only:

```bash
sudo fdisk /dev/disk/by-id/REPLACE_WITH_CONFIRMED_DISK
sudo mkfs.ext4 -L nextcloud-hdd /dev/disk/by-id/REPLACE_WITH_CONFIRMED_DISK-part1
```

The partition suffix depends on the actual device and must be checked with `lsblk`; do not copy this example blindly. `mkfs.ext4` erases the target partition.

## Mount by UUID

Create an explicit mount point and read the new partition UUID:

```bash
sudo mkdir -p /srv/nextcloud-hdd
sudo blkid /dev/disk/by-id/REPLACE_WITH_CONFIRMED_PARTITION
```

Add an `/etc/fstab` line using the actual UUID:

```fstab
UUID=REPLACE_WITH_ACTUAL_UUID  /srv/nextcloud-hdd  ext4  defaults,nofail,x-systemd.device-timeout=30  0  2
```

Then validate before reboot:

```bash
sudo mount -a
findmnt /srv/nextcloud-hdd
df -hT /srv/nextcloud-hdd
```

`nofail` allows the Pi to boot when the USB disk is absent; it does not make it safe to run Nextcloud without the disk. Stop the stack if the mount is missing.

## Nextcloud data directory and permissions

The official Apache image's web server runs as `www-data` (UID/GID 33 in the selected image family). On a fresh filesystem, make a dedicated directory and assign ownership:

```bash
sudo install -d -o 33 -g 33 -m 750 /srv/nextcloud-hdd/ncdata
```

Set `.env` `HDD_MOUNT_PATH=/srv/nextcloud-hdd`, `HDD_MOUNT_UUID` to the actual filesystem UUID, and `NEXTCLOUD_DATA_PATH=/srv/nextcloud-hdd/ncdata` (using the actual values you chose). Before startup, `findmnt -T /srv/nextcloud-hdd/ncdata` must show the expected HDD mount as the containing filesystem. The data subdirectory need not itself be a mount point. Do not set broad world-writable permissions. The directory is named `ncdata`; Nextcloud separately creates a `.ocdata` marker file inside it.

After startup, verify:

```bash
findmnt -T /srv/nextcloud-hdd/ncdata
sudo -u '#33' test -w /srv/nextcloud-hdd/ncdata
docker compose exec -T app ls -ld /var/www/html/data
```

## Remote backup HDD capacity

The laptop's second 2 TB HDD has its own Linux mount point, chosen only after that hardware and distribution are available. The remote repository must live under that mounted filesystem. A matching nominal capacity does not provide room for all source data plus retained versions of changed/deleted files; watch free space on both systems.

## Missing or disconnected HDD

If the disk is absent at startup, a bind mount can point at an ordinary directory on the SD card. This can fill the boot media and create a second, misleading data tree. The Compose bind uses `create_host_path: false`, and the startup guard below prevents Docker from starting its containers if the HDD is missing or has the wrong UUID. Health and backup checks also require Nextcloud's `.ocdata` marker on the expected filesystem.

### Required safeguard for automatic startup

The Compose services use `restart: unless-stopped`; Docker can restart their existing containers during boot before an operator runs mount checks. After mounting the Pi HDD and setting its UUID in `.env`, install the provided drop-in:

```bash
sudo install -d -m 755 /etc/systemd/system/docker.service.d
sudo cp systemd/docker-nextcloud-storage.conf.example /etc/systemd/system/docker.service.d/nextcloud-storage.conf
sudoedit /etc/systemd/system/docker.service.d/nextcloud-storage.conf
sudo systemctl daemon-reload
sudo systemctl restart docker
```

Replace `/REPLACE_WITH_PROJECT_PATH` with the actual repository path on the Pi before restarting Docker. The `ExecStartPre` calls `scripts/check-storage-mount.sh`; if the disk is absent, its UUID differs, or the data directory resolves outside that filesystem, Docker must not start. Native Tailscale can remain available so the owner can connect and repair the mount. The Pi and disk have not been acquired, so this host-specific drop-in cannot be installed or tested here.

If the Pi HDD disconnects while Nextcloud is running, stop the stack as soon as possible. Do not let Nextcloud continue writing to an underlying mount-point directory. Reconnect, verify filesystem health and mount source, then restart. If writes occurred on the fallback directory, preserve both trees and plan a deliberate recovery; do not blindly merge them. If the laptop is offline or its HDD is unmounted, the remote backup job retries and does not write a repository to the laptop's system disk.
