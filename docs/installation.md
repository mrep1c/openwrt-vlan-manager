# Installation

## Before you start

Use an OpenWrt 25.12.x device you administer. Confirm the LAN address and wired port names. Save a current configuration backup **outside** the device. Keep a spare wired management path. Do not connect an unconfigured router's LAN to an existing production LAN. See [factory conversion](operations.md#factory-conversion) for the isolated procedure.

This build targets OpenWrt APK packages. LuCI is optional for SSH users. The package needs UCI, netifd, ubus, procd, firewall4, rpcd, jsonfilter, ip-bridge, BusyBox utilities including flock, setsid and sha256sum, and kernel 802.1Q support. The optional wireless stage requires iw and a working wireless stack. Existing WireGuard networks require the wg command from wireguard-tools. The DHCP option expects a running dnsmasq instance.

Check the device over SSH before installing.

```sh
cat /etc/openwrt_release
df -h /overlay /tmp
for name in apk uci ubus nft fw4 bridge ip jsonfilter rpcd flock setsid sha256sum; do
    command -v "$name" || echo "Missing $name"
done
```

Use the official signed feeds for your firmware to install missing dependencies. For example, if the bridge command is missing, install ip-bridge before isolating a new device.

```sh
apk update
apk add ip-bridge
```

Do not replace the system's trusted signing keys. If the router has no internet access, provision prerequisites using matching signed packages or a firmware image with those components.

## Obtain the release

These examples use the 1.0.1 source version. If that version is unavailable, follow the [local build instructions](../CONTRIBUTING.md#build) to obtain this revision. Verify the package version and do not substitute an older release.

Download files from [GitHub Releases](https://github.com/mrep1c/openwrt-vlan-manager/releases). Select the actual APK or Windows bundle under **Assets**. The automatically generated source archives do not contain the APK.

| File | Purpose |
| --- | --- |
| `luci-app-vlan-manager-1.0.1-r1.apk` | Architecture-independent OpenWrt package |
| `VLAN-Manager-1.0.1-Windows.zip` | APK, checksum, Windows launcher and guides |
| `SHA256SUMS` | Checksums of both downloadable files |

The APK is unsigned. Compare the downloaded file's SHA-256 with the release notes over a trusted connection. A checksum catches corruption. It cannot independently authenticate the publisher. Build with your own keys if your environment requires a signed package.

## Windows installation

1. Download the Windows bundle. From its download directory, check the hash in PowerShell with `Get-FileHash .\VLAN-Manager-1.0.1-Windows.zip -Algorithm SHA256`.
2. Extract the entire ZIP. Keep the APK, installer and included checksum file together.
3. Open **Install.cmd**. Enter the current private IPv4 address on the device's LAN. The installer uses the Windows OpenSSH client and legacy SCP transport. Check the target carefully before typing `INSTALL`.
4. Verify any new host fingerprint through a trusted channel. OpenSSH might request the device password twice. Do not bypass an unexpected host-key warning.
5. The installer verifies both local and uploaded APKs, uses only local packages and checks that rpcd registered the tool. It does not apply a network stage.

If local policy blocks the PowerShell script, use the manual method. The installer deliberately stops on an existing installation.

## Manual installation

On your PC, replace the example address with the actual device LAN IP. These commands assume an OpenSSH client with the legacy SCP option available.

```sh
scp -O luci-app-vlan-manager-1.0.1-r1.apk root@10.55.1.10:/tmp/
ssh root@10.55.1.10
```

On OpenWrt, compare this result with the APK hash in the release notes.

```sh
sha256sum /tmp/luci-app-vlan-manager-1.0.1-r1.apk
```

After verification, allow the unsigned local APK for this command only. Keep network package fetching disabled during this step.

```sh
apk --no-network add --allow-untrusted /tmp/luci-app-vlan-manager-1.0.1-r1.apk
vlan-manager status
ubus list vlan-manager
```

The installation hook reloads rpcd. If LuCI is installed, sign in again over trusted HTTPS. Go to **Network → VLAN Manager**. If the menu is missing, reload rpcd with `/etc/init.d/rpcd reload`, sign in again and refresh the page. For CLI use, run `vlan-manager setup` in the SSH terminal.

## Upgrade and removal

Finish or roll back every active trial first. Confirm that status shows no unsaved stage. Back up the device. Install a newer verified APK using the manual method. Do not force a downgrade or replace package files mid-trial.

To uninstall, run `apk del luci-app-vlan-manager` and sign in to LuCI again. Committed UCI settings and private recovery backups remain on the device. Removing the tool does not undo saved VLAN changes.

Continue with the [configuration and recovery guide](operations.md).
