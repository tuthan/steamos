#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

services="gigabyte-x570-fix.service disable-wakeup.service wifi-wol.service"
mount_units="var-mnt-DataDrive.mount var-mnt-DataDrive.automount"
tracked_units="$services $mount_units"
enabled_units="$services var-mnt-DataDrive.automount"
legacy_units="mnt-DataDrive.mount mnt-DataDrive.automount"
target_systemd_dir=/etc/systemd/system
mount_point=/var/mnt/DataDrive
mount_user=deck
readonly_changed=0

usage() {
    cat <<'USAGE'
Usage: ./steamos-fixes.sh <command>

Commands:
  check      Report whether tracked units are installed and enabled.
  diff       Show differences between tracked files and installed files.
  install    Install tracked systemd units and enable them.
  reinstall  Same as install; intended for use after a SteamOS update.
USAGE
}

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "error: this command must be run with sudo/root" >&2
        exit 1
    fi
}

readonly_is_enabled() {
    command -v steamos-readonly >/dev/null 2>&1 || return 1
    steamos-readonly status 2>/dev/null | grep -qi 'enabled'
}

disable_readonly_if_needed() {
    if readonly_is_enabled; then
        steamos-readonly disable
        readonly_changed=1
    fi
}

restore_readonly_if_needed() {
    if [ "$readonly_changed" -eq 1 ] && command -v steamos-readonly >/dev/null 2>&1; then
        steamos-readonly enable
    fi
}

installed_file_for() {
    case "$1" in
        *.service | *.mount | *.automount) printf '%s/%s\n' "$target_systemd_dir" "$1" ;;
        *) return 1 ;;
    esac
}

files_match() {
    src=$1
    dst=$2

    [ -f "$dst" ] && cmp -s "$src" "$dst"
}

check_file() {
    src=$1
    dst=$(installed_file_for "$src")

    if files_match "$repo_dir/$src" "$dst"; then
        printf 'ok: %s matches %s\n' "$src" "$dst"
    elif [ -f "$dst" ]; then
        printf 'changed: %s differs from %s\n' "$src" "$dst"
        return 1
    else
        printf 'missing: %s is not installed at %s\n' "$src" "$dst"
        return 1
    fi
}

check_units() {
    failed=0

    for unit in $enabled_units; do
        if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
            printf 'ok: %s is enabled\n' "$unit"
        else
            printf 'disabled: %s is not enabled\n' "$unit"
            failed=1
        fi
    done

    return "$failed"
}

run_check() {
    failed=0

    for unit in $tracked_units; do
        check_file "$unit" || failed=1
    done
    check_units || failed=1

    return "$failed"
}

run_diff() {
    for src in $tracked_units; do
        dst=$(installed_file_for "$src")
        if [ -f "$dst" ]; then
            diff -u "$dst" "$repo_dir/$src" || true
        else
            printf 'missing: %s is not installed at %s\n' "$src" "$dst"
        fi
    done
}

install_mount_point() {
    if id -u "$mount_user" >/dev/null 2>&1; then
        mount_group=$(id -gn "$mount_user")
        install -d -o "$mount_user" -g "$mount_group" -m 0755 "$mount_point"
    else
        install -d -m 0755 "$mount_point"
        printf 'warning: user %s does not exist; leaving %s owned by root\n' "$mount_user" "$mount_point" >&2
    fi
}

disable_legacy_mount_units() {
    for unit in $legacy_units; do
        if systemctl list-unit-files "$unit" >/dev/null 2>&1 || [ -e "$target_systemd_dir/$unit" ]; then
            systemctl stop "$unit" >/dev/null 2>&1 || true
            systemctl disable "$unit" >/dev/null 2>&1 || true
            rm -f "$target_systemd_dir/$unit"
        fi
    done
}

set_mounted_drive_owner() {
    if ! id -u "$mount_user" >/dev/null 2>&1; then
        return 0
    fi

    mount_group=$(id -gn "$mount_user")

    systemctl start var-mnt-DataDrive.automount
    if systemctl start var-mnt-DataDrive.mount; then
        current_owner=$(stat -c '%U:%G' "$mount_point")
        current_mode=$(stat -c '%a' "$mount_point")

        if [ "$current_owner" != "$mount_user:$mount_group" ] || [ "$current_mode" != "755" ]; then
            chown "$mount_user:$mount_group" "$mount_point"
            chmod 0755 "$mount_point"
            printf 'set %s owner/mode to %s:%s 0755\n' "$mount_point" "$mount_user" "$mount_group"
        fi
    else
        printf 'warning: could not mount %s now; ownership will not be changed until the drive is mounted\n' "$mount_point" >&2
    fi
}

run_install() {
    need_root
    trap restore_readonly_if_needed EXIT INT TERM
    disable_readonly_if_needed

    install -d -m 0755 "$target_systemd_dir"
    install_mount_point
    disable_legacy_mount_units

    for unit in $tracked_units; do
        install -m 0644 "$repo_dir/$unit" "$target_systemd_dir/$unit"
    done

    systemctl daemon-reload
    systemctl reset-failed $legacy_units $mount_units >/dev/null 2>&1 || true
    systemctl enable $enabled_units
    set_mounted_drive_owner

    printf 'installed SteamOS machine fixes\n'
}

command=${1:-}

case "$command" in
    check) run_check ;;
    diff) run_diff ;;
    install | reinstall) run_install ;;
    -h | --help | help) usage ;;
    *)
        usage >&2
        exit 2
        ;;
esac
