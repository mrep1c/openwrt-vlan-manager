# OpenWrt VLAN Manager

Configure a router or a bridged access point one stage at a time. Preview port changes in LuCI or SSH, test them on the device, then save or roll back that stage. No cloud account, remote controller or QoS package is required.

**OpenWrt 25.12.x · source version 1.0.1.** This revision adds stricter checks before saving and fixes recovery after a failed save. Earlier 1.0.0 downloads lack these fixes. Check the version under Releases or build from this checkout. Tests cover simulated devices and an isolated OpenWrt filesystem. Keep a wired recovery path and an external backup. Test on spare hardware before deployment.

[Releases](https://github.com/mrep1c/openwrt-vlan-manager/releases) · [Installation](docs/installation.md) · [Configuration and recovery](docs/operations.md) · [Build and test](CONTRIBUTING.md)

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

After [installation](docs/installation.md), open **Network → VLAN Manager** in LuCI or run the wizard in a root SSH session.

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

The APK is unsigned. Verify its checksum and source before installing. This project does not collect telemetry. Keep device configuration, credentials, backups and traffic captures private.

[MIT license](LICENSE)
