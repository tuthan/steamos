# SteamOS machine fixes

Small set of machine-local fixes for running SteamOS on this Gigabyte X570 system.

## What is tracked

- `gigabyte-x570-fix.service` disables `thermal_zone1`, which avoids the Gigabyte X570 platform sensor sleep/resume issue.
- `disable-wakeup.service` disables spurious ACPI wake sources (`GPP0`, `SWDS`, `XHC0`) after boot so the machine stays asleep.
- `fstab` is the current known-good `/etc/fstab`, including the SteamOS partitions and the `/mnt/DataDrive` mount.
- `steamos-fixes.sh` checks and reapplies these files after SteamOS updates.

## Install or reinstall

From this repo:

```sh
sudo ./steamos-fixes.sh install
```

This copies the service units into `/etc/systemd/system`, enables them, reloads systemd, and installs `fstab` to `/etc/fstab` after saving a timestamped backup.

Run the one-shot services immediately without rebooting:

```sh
sudo systemctl start gigabyte-x570-fix.service disable-wakeup.service
```

## Check after a SteamOS update

```sh
./steamos-fixes.sh check
```

If anything differs, inspect the changes:

```sh
./steamos-fixes.sh diff
```

Then reapply:

```sh
sudo ./steamos-fixes.sh reinstall
```

`install` and `reinstall` do the same thing. The separate command exists so the intent is obvious when running it after an update.

## Verify the fixes

Check that both units are enabled:

```sh
systemctl is-enabled gigabyte-x570-fix.service disable-wakeup.service
```

Check the current ACPI wake state:

```sh
cat /proc/acpi/wakeup
```

Check the thermal zone mode:

```sh
cat /sys/class/thermal/thermal_zone1/mode
```

## Notes

- This repo is intentionally machine-specific. Do not apply the `fstab` on another machine without checking the UUIDs first.
- The helper will temporarily run `steamos-readonly disable` when that command exists and reports the system as readonly, then restore readonly mode at the end.
- `/etc/fstab` backups are stored next to the real file as `/etc/fstab.backup-YYYYmmdd-HHMMSS`.
