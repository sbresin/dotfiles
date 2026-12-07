#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
guid=9917250713661770942

# Status queries take a name, import takes the approved GUID. The pinned
# generic importer incorrectly uses its pool argument for both operations.
if current=$(zpool get -H -o value guid tank 2>/dev/null); then
    [[ "$current" == "$guid" ]]
    exit
fi

for _ in $(seq 1 10); do
    if zpool import -d /dev/disk/by-id 2>/dev/null | awk -v guid="$guid" '
        $1 == "pool:" { matched = 0 }
        $1 == "id:" && ("x" $2) == ("x" guid) { matched = 1 }
        matched && $1 == "state:" { ready = ($2 == "ONLINE") }
        END { exit !ready }
    '; then
        break
    fi
    sleep 1
done

# One bounded, nonforced attempt also permits the normal degraded-pool case.
zpool import -d /dev/disk/by-id -N "$guid"
[[ "$(zpool get -H -o value guid tank)" == "$guid" ]]
