# Build and test

The runtime is a BusyBox ash CLI, a sourced connection guard, a scoped rpcd adapter, a LuCI JavaScript view, a menu entry and an ACL. Keep new actions behind both a preview and a device-side guard. Avoid introducing platform-specific device names or examples taken from live installations.

## Local tests

Run from a Linux checkout with Python 3, Node.js, BusyBox at /bin/busybox, a C compiler, flock, curl, tar and zstd. The test harness builds the UCI CLI in an isolated temporary directory. Use a clean source tree from the [OpenWrt 25.12 UCI package](https://github.com/openwrt/openwrt/blob/openwrt-25.12/package/system/uci/Makefile). This example pins the version used during testing.

```sh
set -eu
work=$(mktemp -d)
archive='uci-2025.12.02~66127cd7.tar.zst'
curl -fL "https://sources.openwrt.org/$archive" -o "$work/uci.tar.zst"
echo "ff23a9825aeac8da14a7142e985d598043c0287a463279f24863c580622bf18d  $work/uci.tar.zst" | sha256sum -c -
tar --zstd -xf "$work/uci.tar.zst" -C "$work"
python3 test.py "$work/uci-2025.12.02~66127cd7"
node test-ui.js
python3 tests/bundle.py
```

The harness simulates netifd, procd, kernel interfaces, WireGuard, firewall, DHCP, timers and service reloads. The UI tests use a small LuCI adapter. They do not connect to any routers. Before declaring hardware support, test management, rollback, isolation, reboot and real traffic on representative hardware. Submit only synthetic fixtures.

## Build

For the OpenWrt SDK, clone this repository into `package/luci-app-vlan-manager` under a compatible 25.12 SDK. Prepare its feeds and dependencies, then run the following from the SDK root.

```sh
make defconfig
make package/luci-app-vlan-manager/compile V=s
```

For a local unsigned package, use Linux with apk-tools v3, util-linux unshare and unprivileged user namespaces enabled. Run `sh build.sh` from the repository root. Set `APK` to the absolute path of an alternative apk-tools v3 binary if needed. The script packages the runtime file list, checks ownership and verifies extracted files against the inputs. It writes the APK outside the source tree. The published APK uses this local builder. The SDK build path has not been tested in the offline lab.

## Check the built APK and Windows bundle

The Makefile supplies the version, release number, dependencies and runtime file list to the local builder. Run the following checks against the actual local APK. Use a separate output directory. The bundle command writes a ZIP and an external SHA256SUMS file next to the APK. Inside the ZIP the checksum file covers just the APK.

```sh
python3 tests/bundle.py ../luci-app-vlan-manager-1.0.1-r1.apk
```

For a public release, finish testing the exact APK before updating `version`, `release` and `digest` in `install.sh`. Compute `sha256sum install.sh` with LF line endings. Update the versioned raw URL and installer digest in both one-line examples. Run `python3 tests/bundle.py ../luci-app-vlan-manager-1.0.1-r1.apk --release` with the release filename. This verifies the pinned APK and bundles the updated guides. Publish those exact files from the matching tag. Rebuilding an APK can change its digest.

On Windows, extract the ZIP and run `./Install-VLAN-Manager.ps1 -VerifyOnly` from the extracted directory. Compare the ZIP and APK hashes independently against the external file. Verify that a damaged copy fails before any SSH connection.

## Virtual OpenWrt test

An optional Linux lab exercises the built APK, rpcd approval, first AP VLAN with a default gateway, saved and rolled-back stages, router firewall and tagged DHCP. Use an ordinary account with unprivileged user and network namespaces, Linux bridge, veth, nftables and VLAN support. Install iproute2, util-linux, iputils-ping, BusyBox with udhcpc and coreutils. The script uses fresh virtual links. It makes no connection to a physical network.

Place the following official OpenWrt 25.12.7 x86-64 downloads in a separate directory. Verify the [root filesystem](https://downloads.openwrt.org/releases/25.12.7/targets/x86/64/) and the matching signed x86_64 package index before use.

- `openwrt-25.12.7-x86-64-rootfs.tar.gz`
- `packages.adb` from the feed containing ip-bridge
- `ip-bridge-6.18.0-r2.apk` matching the index

```sh
sh tests/openwrt.sh /path/to/lab-inputs ../luci-app-vlan-manager-1.0.1-r1.apk
```

The test checks the pinned filesystem digest and uses the image's own APK keys for the feed. It hides the host's optional bridge netfilter settings inside the disposable filesystem and runs dnsmasq under procd in debug mode without ujail for single-UID namespaces. A chown warning is possible in that lab. No production settings should be changed to replicate these conditions. Physical DSA forwarding, radios, DNS upstreams, production jailing, real VPN peers and reboot recovery require separate checks.

## Privacy and reports

Do not submit real IP plans, serial numbers, MAC addresses, hostnames, device exports, WireGuard keys, endpoints, Wi-Fi passwords, packet captures or raw service dumps. Use minimal invented examples. Report suspected vulnerabilities privately through GitHub's security reporting option when available. Do not disclose secrets even in a private report.
