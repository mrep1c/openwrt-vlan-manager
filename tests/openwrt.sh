#!/bin/sh
# Isolated smoke test. No access to physical interfaces, Internet or host daemons.
set -eu
test "$(id -u)" != 0
src=${1:?directory with OpenWrt x86-64 rootfs, packages.adb and ip-bridge APK}
apk=${2:?path to the locally built VLAN Manager APK}
r=$(mktemp -d)
trap 'rm -rf "$r"' EXIT
fs=$src/openwrt-25.12.7-x86-64-rootfs.tar.gz
echo "abfb7f4c6d9bd0be7da610ae4eff3918a64c8c4373e9128d653adc27535e8651  $fs" | sha256sum -c -
tar --no-same-owner -xzf "$fs" -C "$r"
cp "$src"/ip-bridge-6.18.0-r2.apk "$src"/packages.adb "$r/tmp/"
cp "$apk" "$r/tmp/vm.apk"
mkdir -p "$r/tmp/run/ubus" "$r/tmp/sysinfo" "$r/proc" "$r/sys" "$r/dev" "$r/tmp/lock" "$r/tmp/.uci" "$r/empty"
echo 'Virtual lab' >"$r/tmp/sysinfo/model"
cat >"$r/etc/config/network" <<'EON'
config interface 'loopback'
 option proto 'static'
 option device 'lo'
 list ipaddr '127.0.0.1/8'
config device
 option type 'bridge'
 option name 'br-lan'
 list ports 'edge0'
 list ports 'edge1'
config interface 'lan'
 option proto 'static'
 option device 'br-lan'
 list ipaddr '10.71.8.3/24'
 option gateway '10.71.8.1'
EON
# The isolated user namespace maps one UID. Keep the real init script
# and service, but run dnsmasq in foreground debug mode without ujail.
sed -i -e '/^[[:space:]]*procd_add_jail/d' -e 's/ -k -x / -d -x /' -e 's/--user=dnsmasq/--user=root/' "$r/etc/init.d/dnsmasq"
cat >"$r/tmp/run-test" <<'EOS'
#!/bin/ash
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
set -e
apk --no-network verify /tmp/packages.adb
apk --no-network --repository /tmp/packages.adb add ip-bridge 2>/tmp/bridge.log || { cat /tmp/bridge.log; exit 1; }
ubusd >/tmp/ubuslog 2>&1 &
sleep 1
procd -S >/tmp/procdlog 2>&1 &
sleep 1
ubus list service
/etc/init.d/rpcd start
netifd >/tmp/netlog 2>&1 &
sleep 2
apk --no-network add --allow-untrusted /tmp/vm.apk 2>/tmp/install.log || { cat /tmp/install.log; exit 1; }
sleep 1
uci set dhcp.lan.ignore=1
uci commit dhcp
ip -4 route
ubus list vlan-manager
command -v setsid
uci set 'firewall.@defaults[0].forward=ACCEPT'
uci commit firewall
if vlan-manager plan ap profile=cctv tagged=edge0 >/tmp/check 2>&1; then exit 1; fi
cat /tmp/check
grep -q 'global firewall' /tmp/check
uci set 'firewall.@defaults[0].forward=REJECT'
uci commit firewall
wait_state() {
    i=0
    while [ "$i" -lt 27 ]; do
        current=$(cat /var/run/vlan-manager/current)
        status=$(cat "/var/run/vlan-manager/t.$current/state")
        if [ "$status" = "$1" ]; then return 0; fi
        case "$status" in attention|reverted|aborted) break ;; esac
        sleep 1
        i=$((i+1))
    done
    vlan-manager status
    nft list chain inet fw4 forward
    return 1
}
begin() {
    args="\"stage\":\"${2:-ap}\",\"profile\":\"$1\",\"tagged\":\"edge0\"${3:-}"
    msg=$(ubus call vlan-manager plan "{$args}" | jsonfilter -e '@.message')
    review=$(echo "$msg" | sed -n 's/^Review //p')
    test "${#review}" = 64 || { echo "$msg"; exit 1; }
    result=$(ubus call vlan-manager trial "{$args,\"approval\":\"TRIAL\",\"review\":\"$review\"}")
    test "$(echo "$result" | jsonfilter -e '@.ok')" = 1 || { echo "$result"; exit 1; }
    wait_state testing
}
begin guest
vlan-manager status
bridge vlan show dev edge0
ip -4 route | grep 'default .*dev br-lan.1'
ubus -t 30 call vlan-manager confirm "{\"token\":\"$current\"}"
wait_state saved
test "$(uci get network.lan.device)" = br-lan.1
test "$(uci get network.guest.device)" = br-lan.30
begin iot
vlan-manager stop "$current"
wait_state reverted
test -z "$(uci changes)"
test "$(uci get network.guest.device)" = br-lan.30
if uci -q get network.iot; then exit 1; fi
echo "PASS isolated installation, policy rejection, first AP trunk with gateway, rpcd save and Stop"
/etc/init.d/firewall enable
begin cctv router ',"ip":"10.71.40.1","peer":"10.71.8.10"'
nft list chain inet fw4 forward
nft list chain inet fw4 forward_cctv
touch /tmp/probe
while [ ! -f /tmp/tests-ok ]; do sleep 1; done
vlan-manager confirm "$current"
wait_state saved
test -z "$(uci changes)"
echo "PASS CCTV tagged client blocked from Home, trusted Home peer allowed"
mkdir -p /tmp/resolv.conf.d
/etc/init.d/dnsmasq start
sleep 3
pidof dnsmasq || { ubus call service list '{"name":"dnsmasq"}'; exit 1; }
begin iot router ',"ip":"10.71.20.1","dhcp":"yes"'
touch /tmp/request-lease
while [ ! -f /tmp/lease-ok ]; do sleep 1; done
vlan-manager confirm "$current"
wait_state saved
test -z "$(uci changes)"
echo "PASS real dnsmasq VLAN lease, gateway and DNS option"
EOS
unshare -Urnpfm --mount-proc /bin/sh -se "$r" <<'LAB'
r=$1
mount --make-rprivate /
mount -t proc -o ro proc "$r/proc"
mount -t sysfs -o ro sys "$r/sys"
for f in null random urandom zero; do touch "$r/dev/$f"; mount --bind "/dev/$f" "$r/dev/$f"; done
ip link set dev lo up
unshare -n sleep 210 &
client=$!
unshare -n sleep 210 &
home=$!
sleep 1
for n in 0 1; do
    peer=$client
    if [ "$n" = 1 ]; then peer=$home; fi
    ip link add "edge$n" type veth peer name "port$n"
    ip link set "port$n" netns "$peer"
    nsenter -n -t "$peer" ip link set "port$n" up
done
nsenter -n -t "$client" ip link add link port0 name camera type vlan id 40
nsenter -n -t "$client" ip addr add 10.71.40.10/24 dev camera
nsenter -n -t "$client" ip link set camera up
nsenter -n -t "$client" ip route add default via 10.71.40.1
nsenter -n -t "$home" ip addr add 10.71.8.10/24 dev port1
nsenter -n -t "$home" ip route add default via 10.71.8.3
echo 1 >/proc/sys/net/ipv4/ip_forward
# Simulate an OpenWrt system without optional br_netfilter.
if test -d "$r/proc/sys/net/bridge"; then mount --bind "$r/empty" "$r/proc/sys/net/bridge"; fi
timeout 180s chroot "$r" /bin/ash /tmp/run-test &
job=$!
while [ ! -f "$r/tmp/probe" ]; do
    if ! kill -0 "$job" 2>/dev/null; then wait "$job"; exit 1; fi
    sleep 1
done
nsenter -n -t "$home" ping -q -c 2 -W 2 10.71.40.10
if nsenter -n -t "$client" ping -q -c 2 -W 1 10.71.8.10; then exit 1; fi
touch "$r/tmp/tests-ok"
while [ ! -f "$r/tmp/request-lease" ]; do
    if ! kill -0 "$job" 2>/dev/null; then wait "$job"; exit 1; fi
    sleep 1
done
nsenter -n -t "$client" ip link add link port0 name sensor type vlan id 20
nsenter -n -t "$client" ip link set sensor up
cat >"$r/tmp/lease-check" <<'SCRIPT'
#!/bin/sh
if [ "$1" = bound ]; then echo "$ip $router $dns"; fi
SCRIPT
chmod 700 "$r/tmp/lease-check"
nsenter -n -t "$client" busybox udhcpc -f -n -q -i sensor -s "$r/tmp/lease-check" |
    grep -E '^10\.71\.20\.1[0-9]{2} 10\.71\.20\.1 10\.71\.20\.1$'
touch "$r/tmp/lease-ok"
wait "$job"
LAB
