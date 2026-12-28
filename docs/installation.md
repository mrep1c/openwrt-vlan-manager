# Installation

## One-command install over SSH

Use this for a fresh install or an upgrade from **v1.0.0-r1** on OpenWrt 25.12.x. The device needs HTTPS access to GitHub and working package feeds for missing dependencies. For a device without internet access, use the [Windows bundle](#windows-installation) or [manual installation](#manual-installation).

1. Back up the device and keep a wired management path. Finish or revert any active VLAN Manager trial.
2. Log in over SSH as `root`. Check that you are on the intended router or AP.
3. Copy this entire line into the OpenWrt shell. Run it separately on each device.

```sh
(f=$(mktemp) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" https://raw.githubusercontent.com/mrep1c/openwrt-vlan-manager/v1.0.1/install.sh && echo "8d9ce69274f9e2d91f1e14b778278d6be69d7ecfe6b0fa4f931a4e472962e110  $f" | sha256sum -c - && sh "$f")
```

The command downloads the [v1.0.1 installer](https://github.com/mrep1c/openwrt-vlan-manager/blob/v1.0.1/install.sh) to a temporary file and verifies its SHA-256 before running it. The script checks the firmware and trial state, verifies the APK and installs missing dependencies from your configured feeds with normal signature verification. Only the verified local APK uses `--allow-untrusted`. The script checks the registered RPC methods and cleans up the downloads. Repeating the command checks an existing v1.0.1 installation. It never starts a VLAN trial.

### Verify installation

Look for `VLAN Manager 1.0.1-r1 is installed.` Sign back in to LuCI, refresh the page and open **Network → VLAN Manager**. For SSH-only use, inspect the current layout with `vlan-manager status`, then run `vlan-manager setup`.

```sh
apk --no-network list --installed luci-app-vlan-manager
ubus -v list vlan-manager
vlan-manager status
```

The package list should show `luci-app-vlan-manager-1.0.1-r1`. The `trial` method should include `review`. See [configuration and recovery](operations.md) before applying your first stage.

## Prerequisites for manual or offline installation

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

Use the [v1.0.1 release assets](https://github.com/mrep1c/openwrt-vlan-manager/releases/tag/v1.0.1). GitHub's automatic source archives contain source code only.

| Download | Purpose |
| --- | --- |
| [luci-app-vlan-manager-1.0.1-r1.apk](https://github.com/mrep1c/openwrt-vlan-manager/releases/download/v1.0.1/luci-app-vlan-manager-1.0.1-r1.apk) | OpenWrt package for manual installation |
| [VLAN-Manager-1.0.1-Windows.zip](https://github.com/mrep1c/openwrt-vlan-manager/releases/download/v1.0.1/VLAN-Manager-1.0.1-Windows.zip) | APK, checksum, Windows launcher and guides |
| [SHA256SUMS](https://github.com/mrep1c/openwrt-vlan-manager/releases/download/v1.0.1/SHA256SUMS) | SHA-256 digests for the APK and ZIP |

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

After a manual upgrade, run `/etc/init.d/rpcd reload` so LuCI uses the new RPC methods. Follow [Verify installation](#verify-installation).

## Upgrade and removal

Finish or roll back every active trial first. Check `vlan-manager status` and back up the device. Use the [one-command installer](#one-command-install-over-ssh) to upgrade v1.0.0-r1 or install the new APK manually. The Windows launcher stops if a package is already installed. Avoid downgrades and package changes mid-trial.

To uninstall, run `apk del luci-app-vlan-manager` and sign in to LuCI again. Committed UCI settings and private recovery backups remain on the device. Removing the tool does not undo saved VLAN changes.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Download or TLS error | Check the clock with `date`, DNS, internet access and CA certificates. Use the offline method if GitHub is unavailable. Keep certificate checks enabled. |
| Checksum mismatch | Stop. Compare the file with the release digest and retry from the official URL. Never skip the hash check. |
| Missing dependencies or failed `apk update` | Check free space and the signed feeds for this firmware. Install the missing packages, then repeat the command. |
| Active trial or operation | Check `vlan-manager status`. Let any save or rollback finish. Resolve an outstanding trial before upgrading. |
| Old or missing LuCI controls | Run `/etc/init.d/rpcd reload`, sign in again, then hard-refresh the browser. Check `ubus -v list vlan-manager` for `review`. |

Continue with the [configuration and recovery guide](operations.md).
