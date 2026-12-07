set -euo pipefail
# From the worktree root on Linux: bash tests/check-teddy-ports.sh
if [[ $# != 0 ]]; then
    echo 'usage: bash tests/check-teddy-ports.sh' >&2
    exit 2
fi
nix eval --offline --no-accept-flake-config --raw \
    'path:.#nixosConfigurations.homelab.config.containers.teddycloud.config.networking.nftables.tables' \
    --apply 'tables: builtins.concatStringsSep "\n" (builtins.attrValues (builtins.mapAttrs (name: t: "table ${t.family} ${name} {\n${t.content}\n}\n") tables))' |
    unshare -Urn bash -s 3<&0 <<'NAMESPACE'
set -euo pipefail
unshare --net sleep infinity &
server=$!
trap 'kill "$server" ${listener:-} 2>/dev/null || true' EXIT
trap 'exit 1' INT TERM
srv() { nsenter -t "$server" -n "$@"; }
client_ns=$(readlink /proc/$$/ns/net)
server_ns=
for _ in $(seq 1 100); do
    server_ns=$(readlink "/proc/$server/ns/net")
    if [[ $client_ns != "$server_ns" ]]; then break; fi
    sleep .01
done
[[ -n $server_ns && $client_ns != "$server_ns" ]] || { echo 'server namespace did not start' >&2; exit 1; }
ip link add client type veth peer name mv-enp2s0 netns "$server"
ip addr add 192.168.178.20/24 dev client
ip addr add 198.51.100.2/32 dev client
ip link set client up
srv ip addr add 192.168.178.11/24 dev mv-enp2s0
srv ip addr add 192.168.178.12/24 dev mv-enp2s0
srv ip link set mv-enp2s0 up
srv ip route add 198.51.100.2/32 dev mv-enp2s0
srv nft -f - <&3
srv python3 -m http.server 443 --bind 0.0.0.0 >/dev/null 2>&1 &
listener=$!
for _ in $(seq 1 100); do
    if srv ss -Hln 'sport = :443' | grep -q .; then break; fi
    sleep .01
done
probe() { nc -z -w 1 -s "$1" "$2" "$3"; }
ok() { probe "$1" "$2" "$3" || { echo "expected TCP $3 from $1 to $2"; exit 1; }; }
denied() {
    if probe "$1" "$2" "$3"; then
        echo "unexpected TCP $3 from $1 to $2"; exit 1
    fi
}
ok 192.168.178.20 192.168.178.11 443
ok 192.168.178.20 192.168.178.11 10443
ok 192.168.178.20 192.168.178.12 443
ok 198.51.100.2 192.168.178.11 10443
denied 198.51.100.2 192.168.178.11 443
denied 192.168.178.20 192.168.178.12 10443
denied 198.51.100.2 192.168.178.12 10443
echo 'LAN 443/10443 and routed IPv4 10443 work; routed direct 443 and wrong destination blocked'
NAMESPACE
