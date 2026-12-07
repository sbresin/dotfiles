#!/usr/bin/env bash
set -euo pipefail

ready() {
    local type uuid source subvol
    case "$1" in
        /srv/data|/srv/ssd-storage)
            read -r type uuid source subvol < <(findmnt -rn -M "$1" -o FSTYPE,UUID,SOURCE,FSROOT) || return 1
            [[ "$type" == btrfs ]] || return 1
            if [[ "$1" == /srv/data ]]; then
                [[ "$uuid" == a7e2ea2a-5d03-4478-9a28-0429ae8ebe2f && "$subvol" == / ]]
            else
                [[ "$source" == '/dev/mapper/crypted[/@ssd-storage]' && "$subvol" == /@ssd-storage ]]
            fi
            ;;
        /tank)
            [[ "$(zpool get -H -o value guid tank)" == 9917250713661770942 ]] || return 1
            [[ "$(findmnt -rn -M /tank -o FSTYPE,SOURCE)" == 'zfs tank' ]] || return 1
            [[ "$(findmnt -rn -M /tank/backups -o FSTYPE,SOURCE)" == 'zfs tank/backups' ]] || return 1
            [[ "$(zfs list -H -t filesystem -o name,mountpoint,mounted -r tank)" == $'tank\t/tank\tyes\ntank/backups\t/tank/backups\tyes' ]]
            ;;
        *) return 1 ;;
    esac
}

if [[ "$#" != 1 ]]; then exit 2; fi
case "$1" in
    --exports)
        for root in /tank /srv/data /srv/ssd-storage; do
            if ready "$root"; then
                options=rw,sync,root_squash,no_subtree_check,mountpoint
                case "$root" in
                    /tank) options+=,crossmnt,fsid=10 ;;
                    /srv/data) options+=,fsid=20 ;;
                    /srv/ssd-storage) options+=,fsid=30 ;;
                esac
                printf '%s 192.168.178.0/24(%s) 100.64.0.0/10(%s) fd7a:115c:a1e0::/48(%s)\n' "$root" "$options" "$options" "$options"
                if [[ "$root" == /tank ]]; then
                    options=rw,sync,root_squash,no_subtree_check,mountpoint,fsid=11
                    printf '/tank/backups 192.168.178.0/24(%s) 100.64.0.0/10(%s) fd7a:115c:a1e0::/48(%s)\n' "$options" "$options" "$options"
                fi
            fi
        done
        ;;
    --prepare-media)
        ready /srv/data || exit 1
        if [[ ! -e /srv/data/media ]]; then
            install -d -m2770 -o sebe -g media /srv/data/media
        fi
        ;;
    *) ready "$1" ;;
esac
