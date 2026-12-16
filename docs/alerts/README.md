# Discord alerts

What the live box posts to Discord. Every alert is an embed, and the bar colour says how urgent it is:
red is urgent, orange needs a look, green means it was resolved, and blue is for information.
The messages are in Spanish, as on the live box.

These are rendered from the real payloads the alert scripts build, fed with test data, so the IPs, sizes and names are samples.
After changing a message, run `EXAMPLE_HOST=homelab python3 docs/alerts/render.py` (needs Chromium and ImageMagick).

| | |
|---|---|
| ![Trivy, weekly](trivy-weekly.png) **Trivy, weekly.** On Mondays, the full table of fixable HIGH/CRITICAL, worst first. | ![Trivy, daily](trivy-daily.png) **Trivy, daily.** On the other days, only images that got worse since yesterday; nothing is posted if nothing changed. |
| ![SSH login](ssh-external-login.png) **SSH login from outside.** A login from an IP that is not the LAN, Tailscale or Docker (PAM hook). | ![Wazuh](wazuh.png) **Wazuh.** Rules of level 10 or more, SATA disk failure and new user; at most one message per rule every 30 min. |
| ![New port](new-port.png) **New listening port.** A port open to the network that was not there before; alerts once. | ![Container unhealthy](container-unhealthy.png) **Container.** It turned unhealthy, restarted, or is stuck in a restart loop. |
| ![Container recovered](container-recovered.png) **Container recovered.** The same container is healthy again. | ![Backups](backups.png) **Backups.** The newest backup is stale, or under half the size of the previous one. |
| ![Disk](disk-smart.png) **Disk (SMART).** smartd found errors on a disk. | ![Reboot](unexpected-reboot.png) **Boot.** The box came back up, and the message says whether the previous shutdown was clean. |
| ![Updates](updates.png) **Updates.** Weekly: pending security packages, or a pending reboot. | ![Unit failed](unit-failed.png) **A service failed.** Any unit with `OnFailure=` (backup, deploy, a check): its last log lines, at most once an hour per unit. |
