# Configuration and recovery

## One stage at a time

The LuCI page and the SSH wizard use the same backend. In an interactive SSH session, run `vlan-manager setup`. Select a stage, read the proposed address and port changes and decide whether to test them. The wizard ends after each stage.

| Point | LuCI | SSH |
| --- | --- | --- |
| Choosing settings | Stop without applying | Enter `q` at a selection prompt |
| Reviewing a plan | Stop without applying | Decline the approval word |
| Testing | Stop and roll back | `vlan-manager stop` |
| Tests passed | Check the verification box, then Save this stage | `vlan-manager confirm ID` with the current ID |
| Return later | Reopen Network → VLAN Manager | `vlan-manager status` then `vlan-manager setup` |

The 15-minute timer runs on the device independently of your browser and SSH session. The last minute is reserved for rollback. Closing the browser or losing SSH during a trial leaves the timer running. Stop can interrupt a stalled reload. The supervisor limits each apply, save or recovery worker to 210 seconds. The deadline can initiate recovery sooner, and recovery itself can extend past the timer. An accepted Stop prevents a new Save. After **saving** starts, a later Stop is rejected. Wait for the result. Check for **reverted** before continuing. Each confirmed stage persists independently. A later stop cannot undo an earlier save.

## Existing connections

The manager treats the device's current configuration as the starting point. It checks for pending UCI changes and refuses conflicting interfaces, reserved ports, existing VLAN rows or unsupported layouts. Resolve pending edits in every LuCI session first. Preview approval is tied to the settings, port inventory and saved configuration. A stale preview requires another review. Use one administrator and one session during a trial.

Before applying a stage it records a local baseline. It checks these properties after reload, around confirmation and after rollback.

- The network configuration outside the stage's planned edit set has the same digest. This includes inactive network sections, WireGuard peers, routes and policy rules.
- Previously active netifd interfaces, including dynamic ones, are still up. Their Layer 3 device bindings remain present. The primary LAN device can intentionally move from br-lan to br-lan.1.
- Previously up kernel interfaces and bridge membership still exist. This covers devices outside netifd, such as an independently managed tunnel, when visible in sysfs.
- IPv4 and IPv6 default paths retain their routing table and output device. This check does not test the next hop, internet access or every policy route.
- WireGuard checks use [wg show](https://www.wireguard.com/quickstart/) to compare device identity, peer-to-allowed-IP mappings and interface addresses. The temporary record contains a digest. It excludes private keys, roaming endpoints, handshake times and traffic counters.

Changes that invalidate these checks can abort the trial or trigger rollback. A legitimate change from another manager or a WAN failover can also trigger the guard. The guard cannot guarantee uninterrupted flows, DNS, working encryption, site-to-site routing, peer reachability or application health. Test actual traffic from both sides before saving.

The manager does not cycle healthy VPN or WAN interfaces. It attempts targeted recovery if a previously active VXLAN device vanishes from a dedicated two-member unmanaged bridge. It derives the interface and bridge from the captured state. Other losses fail the checks. A [wireless reload also reloads networking](https://github.com/openwrt/openwrt/blob/openwrt-25.12/package/network/config/wifi-scripts/files/sbin/wifi#L52-L54). Avoid relying solely on an affected remote link.

## Existing access points

Use **AP** for an existing bridge. Before enabling an inactive firewall, check the LAN zone, DHCP services and traffic on every shared network.

- The LAN zone must allow management input. The firewall's global forwarding default must be DROP or REJECT. Broad forwarding allowances can block setup. Inspect custom rules separately. The manager leaves global policy unchanged.
- If LAN masquerading is configured while the firewall is inactive, the manager can disable that dormant setting for a LAN-only zone. If the zone also contains a VPN, a TV bridge or a tunnel, setup stops. Identify which networks need NAT and management access. With a backup and recovery console, separate them into appropriate zones or disable LAN masquerading only after confirming no member uses it. Test those services and the firewall before running Preview again. Never remove an existing tunnel just to pass the check.
- Identify the live trunk, the management path and every port reserved for a dedicated bridge. Verify the AP uses a unique Home address and the upstream router provides DHCP. AP mode does not start an additional DHCP server.

## Factory conversion

Conversion is deliberately different from extending an existing device. It changes the device's role. It expects a plain DSA br-lan, static LAN and standard LAN DHCP section. It rejects extra configured VPNs and routed interfaces, active upstream connections, custom WAN protocols, port forwards and pre-existing bridge VLANs. Use the AP or router stage on an already configured device.

1. Prepare dependencies while isolated from the production LAN. Disconnect WAN and upstream cables before conversion.
2. Connect a PC directly to a LAN port. Use a static PC address in the current subnet. Prepare access to the new subnet if it differs.
3. Select **Convert**. Set a unique, unused, private /24 AP address outside the upstream DHCP pool. Enter the upstream gateway in the same subnet. The AP uses that gateway for DNS. Check for conflicts on the real network separately.
4. Begin the trial. The AP stops dnsmasq and odhcpd, disables LAN DHCP and RA, turns off WAN autostart and keeps a firewall. The WAN jack stays separate.
5. Reconnect at the new address. Verify local administration and DHCP shutdown before saving. After timeout, try the original address and subnet.
6. After saving, connect a LAN port to the upstream network. Verify that client leases come from the intended router. Stop here for a wired AP or add Home Wi-Fi separately.

## Router policies

Choose an unused private /24 with a gateway ending in .1. The default IDs are suggestions. The tool accepts IDs 2–4094 for new VLANs. It checks live IPv4 routes, configured addresses, static routes and WireGuard allowed prefixes with route installation enabled, including offline networks. Check remote networks and offline clients separately.

| Profile | Default ID | Policy for a new router zone |
| --- | --- | --- |
| IoT | 20 | IPv4 internet via the WAN zone, DNS to this VLAN's gateway |
| Guest | 30 | Same access as IoT, four-hour DHCP leases |
| CCTV | 40 | No WAN rule. Optional single Home host can initiate connections to this VLAN. |
| Management | 99 | No WAN rule. Optional single administrator rule for TCP 22 and 443. |
| Custom | Choose an ID | No WAN rule. Optional single Home host can initiate connections to this VLAN. |

Guest and IoT require a masquerading zone named wan. They reject common private, link-local and shared IPv4 destinations before allowing WAN forwarding. They do not configure your resolver. Confirm it listens on the new gateway on port 53. Existing firewall rules or third-party packages may affect effective access.

DHCP is optional. It uses dnsmasq, addresses .100–.199 and a 24-hour lease except for Guest. The tool looks for a newly started dnsmasq process belonging to the managed instance and a matching configuration. Verify a fresh lease, the expected gateway and any advertised DNS with a real client. Leave DHCP off for static-only networks. For CCTV, plan the recorder and camera addressing first. The tool never renumbers clients. The optional trusted Home host on CCTV or Custom can initiate connections to the whole target subnet on all IPv4 protocols. Omit this exception unless needed.

For Management, a host on the Management subnet can be granted access to the router's corresponding address. A Home host instead gets forwarding to management devices. Use a reserved, static admin IP. To add a second management address to a bridged AP, first create its management VLAN, then choose **Address** and specify an administrator on the same management subnet. Verify SSH and HTTPS listener bindings. Home access remains available for recovery. An IP-based rule assumes trusted addressing on the source network.

## Port roles and Wi-Fi

- **Keep unchanged** retains membership. **Tagged trunk** carries the selected VLAN alongside untagged Home VLAN 1. Include the uplink on APs and any downstream trunks. Select the required live uplink on a multi-trunk AP. All selected ports with carrier must stay connected through Save.
- **Untagged access** removes the selected port from Home and sets its new VLAN as the PVID. An unmanaged switch attached to that port moves all downstream clients. Keep a separate connected Home port selected for management. Use `protect=local` only with independent access. An SSH neighbor check is best effort. Never move the port carrying your management session or an existing uplink.
- **Ports** adds members to an existing named VLAN without rebuilding it. Select only the new ports. Removal and reassignment of previously assigned access ports require separate manual review.
- Configure the router and intermediate trunks first. Set up protected Home Wi-Fi before enabling extra networks on a disabled radio. Replacing an open factory SSID disables that factory profile on the selected radio. Check the correct local country and channel settings.
- Use trusted HTTPS or SSH for credentials. Enter a distinct 8–63 character printable ASCII password. Non-Home networks enable wireless client and bridge isolation. The manager checks the new interface on each requested radio, SSID, AP mode, VLAN membership and bridge isolation. It also queries WPA2-PSK where hostapd_cli is available. Verify the password and traffic with real clients on every band. Test across APs separately. Management is wired only.

The supported managed bridge layout has a device named `br-lan`, a `lan` interface on `br-lan.1`, a `home_ports` row for VLAN 1 with native ports such as `lan1:u*`, and named VLAN rows such as `guest_ports`. Additional bridged VLANs use a matching interface and firewall zone, such as `guest`. Unknown layouts, anonymous bridge VLAN rows and swconfig need review. A dedicated router LAN NIC uses tagged subinterfaces directly.

## Preview examples

All examples are synthetic and independent. Replace ports, IDs and IP addresses. Use `trial` instead of `plan` only after reviewing the output. Direct interactive trials also require approval. Wi-Fi passwords are prompted locally.

```sh
vlan-manager plan convert ip=10.55.1.10 peer=10.55.1.1
vlan-manager plan router profile=iot tagged=eth0 ip=10.55.20.1 dhcp=yes
vlan-manager plan router profile=cctv tagged=eth0 ip=10.55.40.1
vlan-manager plan router profile=mgmt tagged=eth0 ip=10.55.99.1 peer=10.55.99.10
vlan-manager plan ap profile=guest tagged=lan1,lan4 uplink=lan1
vlan-manager plan wifi profile=guest ssid=Visitors band=all
vlan-manager plan ap profile=cctv tagged=lan1
vlan-manager plan ports profile=cctv access=lan2 protect=lan1
vlan-manager plan ap profile=mgmt tagged=lan1 access=lan4 protect=lan1
vlan-manager plan address profile=mgmt ip=10.55.99.20 peer=10.55.99.10
```

## Verification and recovery

Check the actual AP association and VLAN lease, isolation, management, DNS, each WAN, VPN traffic to a known remote host and any bridged services. Test a live stream or recording where relevant. Schedule a separate reboot test after saving.

During a trial do not make unrelated edits, restart services, upgrade, uninstall or reboot. The timer reverts the managed pending changes. If it detects other edits or cannot restore the baseline, status can show **attention**. Inspect locally before trying anything else. A crash, stalled process, cabling fault or power loss during a commit can require manual recovery.

Each trial backs up the affected UCI files to its own root-only directory under `/root/vlan-manager-backup.*`. These files can contain private keys and passwords. They stay on the device. Keep them out of tickets, repositories and release archives. The manager does not automatically delete persistent backups. Monitor available flash space. Keep an independent system backup that includes startup settings.

If access fails, use the unaffected wired path, wait for the timer, then check the previous address. Use the device's documented recovery console and external backup if needed. Do not blindly copy configuration files between devices.


### Incomplete recovery

1. From a local console, read `vlan-manager status`. Record the trial ID, diagnostic, backup directory and original Home address. If there is a conflicting edit, preserve it privately before resolving it. Stop checks the entire set of affected packages before rollback. Retry `vlan-manager stop ID` only after removing the conflicting change or restoring the missing connection. Confirm **reverted** and test services again.
2. After power loss, the timer and temporary state are gone. Inspect the corresponding backup's `manifest` for packages and prior service states, and `progress` for the last recorded step. A multi-file save can be interrupted. Compare each listed file with its original and the recorded SHA-256 of the intended result. Use the following read-only example for one package, substituting the exact directory and filename.

```sh
b=/root/vlan-manager-backup.REPLACE
p=network
cat "$b/manifest" "$b/progress"
sha256sum "$b/$p" "/etc/config/$p"
cat "$b/$p.sha256"
```

3. If the current hash matches neither version, keep a separate copy and reconcile it manually. If rolling back a partial write, restore only files matching the intended new hashes from the matching backup. With local recovery access and no active trial, copy the original to a temporary file on the same filesystem and rename it over its matching file. Restore the recorded service startup states with `/etc/init.d/NAME enable` or `disable`. Reboot locally and verify Home, DHCP, firewall, VLANs and dependent connections. If uncertain, use the independent pre-change system backup.
4. Temporary configuration copies are cleared on verified success or rollback. The next trial retires the previous receipt and procd jobs. Inspect free space before each trial. Once reboot and client checks pass, archive needed backups securely off-device. Remove only individually verified, obsolete backup directories. Never delete evidence for a trial needing attention.
