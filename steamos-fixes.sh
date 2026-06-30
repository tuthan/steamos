#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

services="gigabyte-x570-fix.service disable-wakeup.service"
target_systemd_dir=/etc/systemd/system
target_fstab=/etc/fstab
readonly_changed=0

usage() {
    cat <<'EOF'
Usage: ./steamos-fixes.sh <command>

Commands:
  check      Report whether tracked files are installed and units are enabled.
  diff       Show differences between tracked files and installed files.
  install    Install tracked files, enable units, and back up /etc/fstab first.
  reinstall  Same as install; intended for use after a SteamOS update.
EOF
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
        fstab) printf '%s\n' "$target_fstab" ;;
        *.service) printf '%s/%s\n' "$target_systemd_dir" "$1" ;;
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

    for unit in $services; do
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

    check_file fstab || failed=1
    for unit in $services; do
        check_file "$unit" || failed=1
    done
    check_units || failed=1

    return "$failed"
}

run_diff() {
    for src in fstab $services; do
        dst=$(installed_file_for "$src")
        if [ -f "$dst" ]; then
            diff -u "$dst" "$repo_dir/$src" || true
        else
            printf 'missing: %s is not installed at %s\n' "$src" "$dst"
        fi
    done
}

backup_fstab() {
    if [ -f "$target_fstab" ]; then
        backup=$target_fstab.backup-$(date +%Y%m%d-%H%M%S)
        cp -a "$target_fstab" "$backup"
        printf 'backed up %s to %s\n' "$target_fstab" "$backup"
    fi
}

run_install() {
    need_root
    trap restore_readonly_if_needed EXIT INT TERM
    disable_readonly_if_needed

    install -d -m 0755 "$target_systemd_dir"

    for unit in $services; do
        install -m 0644 "$repo_dir/$unit" "$target_systemd_dir/$unit"
    done

    backup_fstab
    install -m 0644 "$repo_dir/fstab" "$target_fstab"

    systemctl daemon-reload
    systemctl enable $services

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
