# Connection checks run in subshells so they cannot change trial state.
# Compare a subset of the live network. Additions are allowed. Never log
# interface dumps, VPN endpoints, addresses or peer information.
valid_device() {
    case "$1" in ''|*[!a-zA-Z0-9_.:-]*|[-.]*|*..*) return 1 ;; esac
}
bridge_members() (
    set +f
    for path in /sys/class/net/*/brif/*; do
        [ -e "$path" ] || continue
        parent=${path%/brif/*}
        printf '%s %s\n' "${parent##*/}" "${path##*/}"
    done
)
vpn_signature() (
    public=$(wg show "$1" public-key 2>/dev/null) || exit 1
    mapping=$(wg show "$1" allowed-ips 2>/dev/null) || exit 1
    [ -n "$public" ] || exit 1
    # Handshakes, roaming endpoints and transfer counters can change legitimately.
    addresses=$(ip addr show dev "$1") || exit 1
    {
        printf '%s\n' "$public"
        printf '%s\n' "$mapping" | sort
        printf '%s\n' "$addresses" | awk '$1=="inet" || $1=="inet6" {print $2}' | sort
    } | sha256sum | cut -d' ' -f1
)
# Keep a digest of the existing network config outside the current stage's
# edit set. Include inactive interfaces, routes, rules and WireGuard peers.
network_signature() (
    settings=$(uci -q show network) || exit 1
    [ -n "$settings" ] || exit 1
    printf '%s\n' "$settings" | awk -v mode="$stage" -v name="$net" '
        {
            key=$0
            sub(/=.*/, "", key)
            split(key, parts, /[.]/)
            section=parts[2]; option=parts[3]
            if (mode=="convert") {
                if (section=="lan" && option~/^(ipaddr|netmask|gateway|dns|ip6assign)$/) next
                if ((section=="wan" || section=="wan6") && option=="auto") next
            }
            if (mode=="ap" || mode=="router" || mode=="ports") {
                if (section=="home_ports" || section==name "_ports") next
                if (mode!="ports" && (section==name || (section=="lan" && option=="device") || option=="vlan_filtering")) next
            }
            if (mode=="address" && section=="mgmt" && option~/^(proto|ipaddr|netmask)$/) next
            print
        }' | sha256sum | cut -d' ' -f1
)
interface_state() (
    state_json=$(ubus -t 3 call "network.interface.$1" status 2>/dev/null) || exit 1
    up=$(printf '%s' "$state_json" | jsonfilter -e '@.up') || exit 1
    case "$up" in
        false|0) echo down; exit 0 ;;
        true|1) ;;
        *) exit 1 ;;
    esac
    device=$(printf '%s' "$state_json" | jsonfilter -e '@.l3_device' 2>/dev/null) || device=
    if [ -z "$device" ]; then
        device=$(printf '%s' "$state_json" | jsonfilter -e '@.device' 2>/dev/null) || device=
    fi
    if [ -n "$device" ]; then
        valid_device "$device" && [ -d "/sys/class/net/$device" ] || exit 1
    fi
    # The LAN binding intentionally changes on the first DSA stage.
    if [ "$1" = lan ]; then echo up; else echo "up ${device:-none}"; fi
)
route_paths() (
    # Use the live binding. Staged UCI can already name the next device.
    lan_state=$(ubus -t 3 call network.interface.lan status) || exit 1
    lan_device=$(printf '%s' "$lan_state" | jsonfilter -e '@.l3_device') || exit 1
    valid_device "$lan_device" || exit 1
    for family in -4 -6; do
        paths=$(ip "$family" route show table all) || exit 1
        printf '%s\n' "$paths" | awk -v family="$family" -v home="$lan_device" '
          $1=="default" {
            iface=""; tab="main"
            for(i=2;i<=NF;i++) {
              if($i=="dev") iface=$(i+1)
              if($i=="table") tab=$(i+1)
            }
            # The first DSA stage moves the LAN default from br-lan to br-lan.1.
            if(iface==home && (iface=="br-lan" || iface=="br-lan.1")) iface="@lan"
            if(iface!="") print family,tab,iface
          }'
    done
)
snapshot_connections() (
    network_signature >"$d/protected" || exit 1
    [ -s "$d/protected" ] || exit 1
    names=$(ubus list 'network.interface.*') || exit 1
    [ -n "$names" ] || exit 1
    : >"$d/online"
    : >"$d/vpn"
    bridge_members >"$d/members" || exit 1
    route_paths >"$d/routes" || exit 1
    if [ "$stage" = convert ] && [ -s "$d/routes" ]; then
        echo "Disconnect upstream links and verify this is a factory device before conversion." >&2
        exit 1
    fi
    # Include dynamic netifd objects as well as configured interfaces.
    for obj in $names; do
        case "$obj" in network.interface.*) name=${obj#network.interface.} ;; *) exit 1 ;; esac
        valid_device "$name" || exit 1
        info=$(interface_state "$name") || exit 1
        [ "$info" != down ] || continue
        case "$stage:$name" in
            convert:lan|convert:loopback) ;;
            convert:*) echo "Conversion blocked by an active non-LAN interface." >&2; exit 1 ;;
        esac
        printf '%s %s\n' "$name" "$info" >>"$d/online"
    done
    grep -q '^lan up$' "$d/online" || exit 1
    # Include kernel interfaces even if managed by a daemon outside netifd.
    : >"$d/links"
    set +f
    for flags in /sys/class/net/*/flags; do
        [ -r "$flags" ] || continue
        bits=$(cat "$flags") || exit 1
        [ "$((bits & 1))" = 1 ] || continue
        dir=${flags%/flags}
        link=${dir##*/}
        valid_device "$link" || exit 1
        if [ "$stage" = convert ]; then
            case "$link" in
                lo|br-lan) ;;
                *)
                    # Factory Ethernet uplinks can be administratively up without a cable.
                    if [ ! -e "$dir/device" ] && [ ! -e "/sys/class/net/br-lan/brif/$link" ] &&
                        [ ! -d "$dir/phy80211" ]; then
                        echo "Unexpected active virtual device. Conversion refused." >&2
                        exit 1
                    fi
                    if [ "$link" = "$(get network.wan.device)" ]; then continue; fi ;;
            esac
        fi
        printf '%s\n' "$link" >>"$d/links"
    done
    if command -v wg >/dev/null; then
        wg_links=$(wg show interfaces 2>/dev/null) || exit 1
        for link in $wg_links; do
            valid_device "$link" || exit 1
            signature=$(vpn_signature "$link") || exit 1
            printf '%s %s\n' "$link" "$signature" >>"$d/vpn"
        done
    fi
    for cfg in $(sections network interface); do
        [ "$(get "network.$cfg.proto")" = wireguard ] || continue
        if grep -Fq "$cfg up " "$d/online"; then
            awk -v name="$cfg" '$1==name {found=1} END{exit !found}' "$d/vpn" || exit 1
        fi
    done
    echo "Guarding $(wc -l <"$d/online") active interfaces and $(wc -l <"$d/vpn") WireGuard devices."
)
connections_ok() (
    [ -s "$d/online" ] && [ -f "$d/vpn" ] && [ -f "$d/members" ] &&
        [ -f "$d/routes" ] && [ -f "$d/links" ] || exit 1
    signature=$(network_signature) || exit 1
    [ -n "$signature" ] && [ "$signature" = "$(cat "$d/protected")" ] || exit 1
    while read -r name expected; do
        actual=$(interface_state "$name") || exit 1
        [ "$actual" = "$expected" ] || exit 1
    done <"$d/online"
    while read -r parent member; do
        [ -e "/sys/class/net/$parent/brif/$member" ] || exit 1
    done <"$d/members"
    while read -r link; do
        flags=$(cat "/sys/class/net/$link/flags" 2>/dev/null) || exit 1
        [ "$((flags & 1))" = 1 ] || exit 1
    done <"$d/links"
    while read -r link old; do
        new=$(vpn_signature "$link") || exit 1
        [ "$new" = "$old" ] || exit 1
    done <"$d/vpn"
    routes=$(route_paths) || exit 1
    while read -r path; do
        printf '%s\n' "$routes" | grep -Fxq -e "$path" || exit 1
    done <"$d/routes"
)
# Only repair a proven lost VXLAN member on a dedicated unmanaged bridge.
# Never cycle a WireGuard link, WAN or unrelated bridge to fix a failed check.
repair_overlays() (
    while read -r overlay state device; do
        [ -n "$device" ] && [ "$device" != none ] || continue
        [ ! -e "/sys/class/net/$device" ] || continue
        [ "$(get "network.$overlay.proto")" = vxlan ] || continue
        parent=$(awk -v dev="$device" '$2==dev {print $1}' "$d/members")
        [ -n "$parent" ] && [ "$parent" != br-lan ] || continue
        owner=$(awk -v dev="$parent" '$3==dev {print $1}' "$d/online")
        safe_name "$owner" && [ "$(get "network.$owner.proto")" = none ] || continue
        [ "$(get "network.$owner.device")" = "$parent" ] || continue
        [ "$(awk -v b="$parent" '$1==b {n++} END{print n+0}' "$d/members")" = 2 ] || continue
        ubus -t 5 call "network.interface.$owner" down >/dev/null 2>&1 || continue
        sleep 2
        ubus -t 5 call "network.interface.$overlay" down >/dev/null 2>&1 || :
        sleep 2
        ubus -t 5 call "network.interface.$overlay" up >/dev/null 2>&1 || :
        sleep 5
        ubus -t 5 call "network.interface.$owner" up >/dev/null 2>&1 || :
        sleep 5
    done <"$d/online"
)
wait_connections() (
    repair_overlays || exit 1
    count=0
    until connections_ok; do
        [ "$count" -lt 6 ] || exit 1
        [ "$(state)" != applying ] || [ ! -e "$d/stop" ] || exit 1
        count=$((count+1))
        sleep 3
    done
)
