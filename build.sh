#!/bin/sh
# Local, unsigned build using apk-tools v3 and an unprivileged user namespace.
set -eu
cd "$(dirname "$0")"
apk=${APK:-apk}
name=$(sed -n 's/^PKG_NAME:=//p' Makefile)
version=$(sed -n 's/^PKG_VERSION:=//p' Makefile)
release=$(sed -n 's/^PKG_RELEASE:=//p' Makefile)
deps=$(sed -n 's/^  DEPENDS:=//p' Makefile | tr -d '+')
license=$(sed -n 's/^PKG_LICENSE:=//p' Makefile)
title=$(sed -n 's/^  TITLE:=//p' Makefile)
test "$name" = luci-app-vlan-manager
printf '%s\n' "$version-r$release" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+-r[0-9]+$'
test -n "$deps" && test -n "$title" && test -n "$license" || exit 1
out=${1:-../$name-$version-r$release.apk}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Only package the reviewed runtime files, even in a dirty working tree.
files=$(awk '$1=="$(INSTALL_BIN)" || $1=="$(INSTALL_DATA)" {sub("^./root/","",$2);print $2}' Makefile)
test "$(printf '%s\n' "$files" | sort -u | wc -l)" -eq 6
set -f
for file in $files; do
    case "$file" in /*|*..*|*[!a-zA-Z0-9_/.-]*) exit 1 ;; esac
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
    "$2" mkpkg --info "name:$4" --info "version:$5" \
        --info "description:$6" --info "license:$7" \
        --info "arch:noarch" --info "depends:$8" \
        --script "post-install:$1/post-install" --files "$1/files" --output "$3"
' sh "$work" "$apk" "$out" "$name" "$version-r$release" "$title" "$license" "$deps"
"$apk" verify --allow-untrusted "$out"
mkdir "$work/unpacked"
"$apk" extract --allow-untrusted --destination "$work/unpacked" "$out"
diff -r "$work/files" "$work/unpacked"
"$apk" adbdump "$out" >"$work/manifest"
grep -Fxq "  name: $name" "$work/manifest"
grep -Fxq "  version: $version-r$release" "$work/manifest"
grep -Fxq "  arch: noarch" "$work/manifest"
grep -Fxq "  license: $license" "$work/manifest"
printf '%s\n' $deps | sort >"$work/expected"
awk '/^  depends:/ {readdeps=1;next} /^[^ ]/ {readdeps=0} readdeps && $1=="-" {print $2}' "$work/manifest" | sort >"$work/actual"
diff "$work/expected" "$work/actual"
awk '/(user|group):/ {if ($2!="root") exit 1; n++} END {if (!n) exit 1}' "$work/manifest"
grep -E 'name:|mode:|post-install' "$work/manifest" | tail -15
sha256sum "$out"
