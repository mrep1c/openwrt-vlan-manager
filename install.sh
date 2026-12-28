#!/bin/sh
# Online installer for one OpenWrt device. No VLAN stage starts here.
set -eu
umask 077

version=1.0.1
release=1
package=luci-app-vlan-manager
file="$package-$version-r$release.apk"
digest=8289d20b15d69e84b8a999de27f5ddd4531743797c5954397e6fc4650455e0e4
url="https://github.com/mrep1c/openwrt-vlan-manager/releases/download/v$version/$file"

fail() { echo "VLAN Manager: $*" >&2; exit 1; }
installed() { apk --no-network info -e "$1" >/dev/null; }
registered() {
    ubus -v list vlan-manager 2>/dev/null | grep -q '"trial".*"review"'
}
verify() {
    installed "$package=$version-r$release" || fail "Package version check failed."
    test -x /usr/sbin/vlan-manager || fail "Missing VLAN Manager executable."
    # A local APK upgrade can leave the previous rpcd method list cached.
    if ! registered; then
        /etc/init.d/rpcd reload || fail "Package installed. Check the rpcd service."
    fi
    tries=0
    until registered; do
        tries=$((tries+1))
        [ "$tries" -lt 10 ] || fail "Package installed. Check rpcd registration with ubus list vlan-manager."
        sleep 1
    done
    echo "VLAN Manager $version-r$release is installed."
    echo "Sign back in to LuCI and open Network > VLAN Manager, or run vlan-manager setup."
}

[ "$(id -u)" = 0 ] || fail "Run as root on the OpenWrt device."
grep -q "^DISTRIB_RELEASE='25\.12\." /etc/openwrt_release 2>/dev/null ||
    fail "Requires OpenWrt 25.12.x."
for tool in apk ubus uci wget mktemp sha256sum flock setsid; do
    command -v "$tool" >/dev/null || fail "Missing $tool. Check the installation guide."
done
[ ! -e /usr/sbin/ap-vlans ] || fail "Resolve the existing ap-vlans installation first."
current=no
if installed "$package=$version-r$release"; then
    current=yes
elif installed "$package"; then
    installed "$package=1.0.0-r1" || fail "Unexpected installed version. Review it before changing packages."
    echo "Upgrading VLAN Manager from 1.0.0-r1."
elif [ -e /usr/sbin/vlan-manager ]; then
    fail "Found an unmanaged copy of VLAN Manager. Inspect it before installing."
fi

# Share the stage lock with the CLI throughout the upgrade.
base=/var/run/vlan-manager
if [ ! -d "$base" ]; then mkdir -m 700 "$base"; fi
[ ! -L "$base" ] && ls -nd "$base" | awk '$1=="drwx------" && $3==0 {ok=1} END {exit !ok}' ||
    fail "Unsafe runtime directory."
exec 9>"$base/lock"
flock -n 9 || fail "Another operation is in progress. Check vlan-manager status."
if [ -e "$base/current" ]; then
    token=$(cat "$base/current")
    case "$token" in ''|*[!A-Za-z0-9]*) fail "Invalid trial ID. Check vlan-manager status." ;; esac
    case "$(cat "$base/t.$token/state")" in
        saved|reverted|aborted) ;;
        *) fail "Resolve the current trial first. Run vlan-manager status." ;;
    esac
fi

if [ "$current" = yes ]; then
    verify
    exit 0
fi

tmp=$(mktemp -d /tmp/vlan-install.XXXXXX)
trap 'rm -f "$tmp/$file"; rmdir "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
wget -O "$tmp/$file" "$url" || fail "Download failed. Check the clock, DNS and HTTPS access to GitHub."
echo "$digest  $tmp/$file" | sha256sum -c - || fail "APK checksum mismatch. Installation cancelled."

# Keep feed verification enabled. The exception below applies to the local APK only.
set --
for dep in rpcd jsonfilter firewall4 ip-bridge; do
    if ! installed "$dep"; then set -- "$@" "$dep"; fi
done
if [ "$#" -gt 0 ]; then
    echo "Installing missing dependencies from configured feeds: $*"
    apk update
    apk add "$@"
fi
apk --no-network add --allow-untrusted "$tmp/$file"
sleep 1
verify
