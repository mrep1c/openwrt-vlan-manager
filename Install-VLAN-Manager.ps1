[CmdletBinding()]
param(
    [string]$Address,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
$expected = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SHA256SUMS') -Raw).Trim()
if ($expected -cnotmatch '^([0-9a-f]{64})  (luci-app-vlan-manager-[0-9]+\.[0-9]+\.[0-9]+-r[0-9]+\.apk)$') {
    throw 'Invalid checksum file.'
}
$digest = $Matches[1]
$packageName = $Matches[2]
$package = Join-Path $PSScriptRoot $packageName
if ((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ine $digest) {
    throw 'Package checksum mismatch.'
}
Write-Host "Local package verified  $digest"
if ($VerifyOnly) { return }
if (!$Address) { $Address = Read-Host 'OpenWrt device IPv4 address' }
if ($Address -notmatch '^(10\.\d{1,3}|172\.(1[6-9]|2[0-9]|3[01])|192\.168)\.\d{1,3}\.\d{1,3}$') { throw 'Choose a private IPv4 address.' }
foreach ($part in $Address.Split('.')) {
    if ([int]$part -gt 255 -or $part -match '^0[0-9]') { throw 'Invalid IPv4 address.' }
}
$target = "root@$Address"
$remote = '/tmp/vlan-manager-' + [guid]::NewGuid().ToString('N') + '.apk'
Get-Command ssh.exe, scp.exe -ErrorAction Stop | Out-Null
Write-Host "Install VLAN Manager on $Address only. Network settings stay unchanged."
Write-Host 'Verify the SSH host fingerprint on first connection. OpenSSH may ask for the device password twice.'
if ((Read-Host 'Type INSTALL to proceed') -cne 'INSTALL') { Write-Host 'Cancelled.'; return }
# Legacy SCP transport works with Dropbear without an SFTP server.
& scp.exe -O -o ConnectTimeout=8 $package ("{0}:{1}" -f $target,$remote)
if ($LASTEXITCODE -ne 0) { throw 'Upload failed. No install attempted.' }

# Fixed shell template. No password or interactive port input appears in the command.
$install = @'
set -e
file=__FILE__
trap 'rm -f $file' EXIT
test -f $file
test ! -L $file
case $(sha256sum $file) in __HASH__' '*) echo 'Upload verified';; *) echo 'Upload checksum mismatch'; exit 1 ;; esac
grep -q '^DISTRIB_RELEASE=.25\.12\.' /etc/openwrt_release || { echo 'Requires OpenWrt 25.12.x'; exit 1; }
lan=$(uci -q get network.lan.device)
ip -4 addr show dev $lan | grep -F 'inet __IP__/' >/dev/null || { echo 'Use the wired LAN address of the target device'; exit 1; }
if [ -x /usr/sbin/ap-vlans ]; then echo 'Found another VLAN tool at /usr/sbin/ap-vlans. Finish any active trial and remove the conflicting package first.'; exit 1; fi
if [ -x /usr/sbin/vlan-manager ]; then echo 'Already installed. Check status before any upgrade.'; /usr/sbin/vlan-manager status; exit 0; fi
for tool in apk bridge fw4 flock setsid jsonfilter rpcd; do command -v $tool >/dev/null || { echo Missing $tool. Install prerequisites from signed OpenWrt feeds first.; exit 1; }; done
cat /tmp/sysinfo/model
apk --no-network add --allow-untrusted $file
sleep 2
/usr/sbin/vlan-manager status
ubus list vlan-manager | grep -Fx vlan-manager || { echo 'Check rpcd registration'; exit 1; }
'@
$install = $install.Replace('__FILE__',$remote).Replace('__HASH__',$digest).Replace('__IP__',$Address).Replace([string][char]13,'')
& ssh.exe -T -o ConnectTimeout=8 -o StrictHostKeyChecking=yes $target $install
if ($LASTEXITCODE -ne 0) { throw "Install or verification failed. Review output. Check $remote if SSH disconnected." }
Write-Host "If LuCI is installed, sign in at https://$Address/ and choose Network > VLAN Manager."
Write-Host "Or run ssh -t $target vlan-manager setup"
