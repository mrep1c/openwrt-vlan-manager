# OpenWrt VLAN Manager

Configure a router or a bridged access point one stage at a time. Preview port changes in LuCI or SSH, test them on the device, then save or roll back that stage. No cloud account, remote controller or QoS package is required.

## One-command install

**OpenWrt 25.12.x · [v1.0.1](https://github.com/mrep1c/openwrt-vlan-manager/releases/tag/v1.0.1)** · [Windows ZIP](https://github.com/mrep1c/openwrt-vlan-manager/releases/download/v1.0.1/VLAN-Manager-1.0.1-Windows.zip) · [Manual installation](docs/installation.md#manual-installation)

Connect by SSH as `root` to the router or AP you want to manage. Finish any active trial and save a backup first. Run this line on each device with internet access.

```sh
(f=$(mktemp) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" https://raw.githubusercontent.com/mrep1c/openwrt-vlan-manager/v1.0.1/install.sh && echo "8d9ce69274f9e2d91f1e14b778278d6be69d7ecfe6b0fa4f931a4e472962e110  $f" | sha256sum -c - && sh "$f")
```

This checks the [installer](https://github.com/mrep1c/openwrt-vlan-manager/blob/v1.0.1/install.sh) and APK against pinned SHA-256 hashes, installs missing dependencies from configured feeds and verifies the LuCI controls. It also upgrades v1.0.0. Installation leaves VLAN configuration to you.

Sign back in to LuCI and open **Network → VLAN Manager**, or run `vlan-manager setup` over SSH. Start with the router and configure each downstream AP separately. Keep a wired recovery path.

[Installation and troubleshooting](docs/installation.md) · [Configuration and recovery](docs/operations.md) · [Build and test](CONTRIBUTING.md)

## Choose a stage

| Goal | Stage | What changes |
| --- | --- | --- |
| Turn a factory router into a wired AP | Convert | LAN address, gateway, DNS, WAN autostart, DHCP and RA |
| Route a new VLAN | Router | Tagged LAN device or bridge membership, IPv4 gateway, firewall and optional DHCP |
| Carry a VLAN to another AP | AP | Tagged ports and optional untagged access ports |
| Add a port later | Ports | Extend an existing named bridge VLAN |
| Broadcast an SSID | Wi-Fi | One WPA2-CCMP network on 2.4 GHz, 5 GHz or both available bands |
| Add an AP management path | Address | A second IP and a restricted SSH and HTTPS rule, keeping the Home address |

Use the built-in profiles for IoT (20), Guest (30), CCTV (40) and Management (99), or choose your own VLAN ID. Home stays untagged on trunks. CCTV and Management have no WAN allowance by default.

## Start with a preview

Check the current layout before starting the wizard.

```sh
vlan-manager status
vlan-manager setup
```

An example for a router with one LAN device named `eth0` is shown below. Replace the device and subnet with values for your network. This command only previews.

```sh
vlan-manager plan router profile=guest tagged=eth0 ip=10.55.30.1 dhcp=yes
```

You can cancel before applying, use **Stop and roll back** during a trial or run `vlan-manager stop`. Once saving begins, Stop is unavailable. Check status for the result. Each save completes one stage. The 15-minute rollback timer runs on the device. The final minute is reserved for rollback.

For an AP with several trunks, select the live uplink. To move an access port, identify a separate Home management port or confirm independent console access. Review the [existing AP checklist](docs/operations.md#existing-access-points) before starting.

## What happens to existing connections?

The manager checks active OpenWrt network interfaces, bridge membership, administratively up kernel links, default routing paths and WireGuard state. It compares a digest of network configuration outside the planned edit set, including inactive interface and peer sections. A failed check blocks the trial or requests rollback. Read the [exact checks and limitations](docs/operations.md#existing-connections) before making changes.

Reloads can briefly interrupt traffic. An interface can be up while a VPN peer, internet service or multicast stream is unreachable. Verify actual traffic before confirming. Avoid using your only remote VPN session to change its underlying network.

## Scope

Supports a physical LAN NIC on a router, a simple DSA `br-lan`, or the named `br-lan.1` layout described in the guide. The tool adds IPv4 networks and extends port membership. It leaves external switches, bridges on other devices, VPN provisioning, IPv6 policy, client addressing and QoS to their existing tools. Unsupported layouts need manual review.

The APK is unsigned. Review the source and verify the checksum before manual installation. Tests cover simulated devices and an isolated OpenWrt 25.12.7 system. Test on spare hardware before deployment. This project does not collect telemetry. Keep device configuration, credentials, backups and traffic captures private.

[MIT license](LICENSE)
