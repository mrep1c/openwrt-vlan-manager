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
```

The harness simulates netifd, procd, kernel interfaces, WireGuard, firewall, DHCP, timers and service reloads. The UI tests use a small LuCI adapter. They do not connect to any routers. Before declaring hardware support, test management, rollback, isolation, reboot and real traffic on representative hardware. Submit only synthetic fixtures.

## Build

For the OpenWrt SDK, clone this repository into `package/luci-app-vlan-manager` under a compatible 25.12 SDK. Prepare its feeds and dependencies, then run the following from the SDK root.

```sh
make defconfig
make package/luci-app-vlan-manager/compile V=s
```

For a local unsigned package, use Linux with apk-tools v3, util-linux unshare and unprivileged user namespaces enabled. Run `sh build.sh` from the repository root. Set `APK` to the absolute path of an alternative apk-tools v3 binary if needed. The script packages the runtime file list, checks ownership and verifies extracted files against the inputs. It writes the APK outside the source tree. The published APK uses this local builder. The SDK build path has not been tested in the offline lab.

## Privacy and reports

Do not submit real IP plans, serial numbers, MAC addresses, hostnames, device exports, WireGuard keys, endpoints, Wi-Fi passwords, packet captures or raw service dumps. Use minimal invented examples. Report suspected vulnerabilities privately through GitHub's security reporting option when available. Do not disclose secrets even in a private report.
