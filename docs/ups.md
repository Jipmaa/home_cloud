# UPS and power protection

An UPS (uninterruptible power supply), called an *onduleur* in French, is a battery-backed power unit. It keeps equipment powered during short outages and can report battery state to the computer so it can shut down cleanly before the battery is depleted.

## Decision for this project

Use an UPS for the Raspberry Pi and its Nextcloud HDD before relying on the server for irreplaceable family photos. The UPS improves availability and reduces the risk from abrupt power loss; it does not replace the remote backup. A long outage, failed UPS battery or hardware fault can still stop the server.

Choose a unit with:

- enough rated watts and VA for the Pi power supply and the HDD enclosure's power supply, with headroom for startup/load peaks;
- a USB data connection with a model and driver listed in the [NUT hardware compatibility list](https://networkupstools.org/stable-hcl.html), so the Pi can read line and battery state;
- automatic return of output power when mains returns after a low-battery shutdown;
- battery-backed outlets that fit the power adapters used in France.

Do not size the UPS from the Pi board alone. Confirm whether the 2 TB HDD enclosure has its own power adapter or draws power over USB. Raspberry Pi recommends a 5 V / 5 A USB-C supply for a Pi 5 with high-power peripherals; a supply capable of 5 A enables up to 1.6 A for USB peripherals. If the HDD draws more than the Pi can safely provide, use a separately powered enclosure or hub. See [Raspberry Pi power guidance](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html).

If the household wants to reach the cloud during a local power outage, connect the internet modem/ONT and router to battery-backed UPS outlets too. Otherwise the Pi can remain powered but inaccessible remotely while network equipment is off. Include their load when sizing the UPS.

## Shutdown behavior

Connect the UPS USB data port to the Pi and configure Network UPS Tools (NUT) on Raspberry Pi OS. The Pi should monitor the UPS as the primary system and request an orderly OS shutdown when the UPS reports low battery or a configured safe-runtime threshold. Leave enough battery reserve for Nextcloud, PostgreSQL, Docker and filesystem shutdown. Do not configure the UPS merely as a power strip with no monitoring.

The UPS should restore its outlets automatically after mains power returns. Raspberry Pi 5 normally boots when power is applied; verify the bootloader setting and test recovery after installation. After the Pi boots, Docker's restart policies restore the containers, Tailscale Serve configured with `--bg` resumes, and the persistent backup timer catches up if it missed its scheduled time.

## Commissioning and maintenance

After selecting the exact HDD enclosure and UPS, check its NUT compatibility and size its runtime using the measured total load. Configure NUT's shutdown threshold and enable its systemd services. Test the complete sequence under supervision: remove mains power, confirm NUT detects battery operation, restore mains before shutdown, then repeat and let NUT perform a graceful shutdown. Confirm that the UPS restores power automatically and that the Pi, HDD mount, Docker containers, Tailscale and Nextcloud return to service. Review battery health and replace the battery when its self-test or runtime no longer meets the shutdown requirement.

Do not perform the power-cut test while Nextcloud holds the only copy of valuable data. Keep the nightly remote backup and rehearse a restore independently.
