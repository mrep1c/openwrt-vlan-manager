#!/bin/sh
# Local, unsigned build using apk-tools v3 and an unprivileged user namespace.
set -eu
cd "$(dirname "$0")"
apk=${APK:-apk}
out=${1:-../luci-app-vlan-manager-1.0.0-r1.apk}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Only package the reviewed runtime files, even in a dirty working tree.
for file in usr/sbin/vlan-manager usr/libexec/rpcd/vlan-manager \
    usr/share/vlan-manager/connections.sh usr/share/luci/menu.d/luci-app-vlan-manager.json \
    usr/share/rpcd/acl.d/luci-app-vlan-manager.json www/luci-static/resources/view/vlan-manager.js; do
    test -f "root/$file" && test ! -L "root/$file" || exit 1
    mkdir -p "$work/files/${file%/*}"
    cp "root/$file" "$work/files/$file"
done
find "$work/files" -type d -exec chmod 755 {} +
find "$work/files" -type f -exec chmod 644 {} +
chmod 755 "$work/files/usr/sbin/vlan-manager" "$work/files/usr/libexec/rpcd/vlan-manager"
sed -n '/^define Package\/luci-app-vlan-manager\/postinst$/,/^endef$/p' Makefile |
    sed '1d;$d;s/\$\$/\$/g' >"$work/post-install"
sh -n "$work/post-install"
unshare -Ur sh -ec '
    "$2" mkpkg --info "name:luci-app-vlan-manager" --info "version:1.0.0-r1" \
        --info "description:OpenWrt VLAN Manager" --info "license:MIT" \
        --info "arch:noarch" --info "depends:rpcd jsonfilter firewall4 ip-bridge" \
        --script "post-install:$1/post-install" --files "$1/files" --output "$3"
' sh "$work" "$apk" "$out"
"$apk" verify --allow-untrusted "$out"
mkdir "$work/unpacked"
"$apk" extract --allow-untrusted --destination "$work/unpacked" "$out"
diff -r "$work/files" "$work/unpacked"
"$apk" adbdump "$out" >"$work/manifest"
awk '/(user|group):/ {if ($2!="root") exit 1; n++} END {if (!n) exit 1}' "$work/manifest"
grep -E 'name:|mode:|post-install' "$work/manifest" | tail -15
sha256sum "$out"
