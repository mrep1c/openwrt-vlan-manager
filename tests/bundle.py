"""Check the release filenames. Pass a verified APK to also build and verify its Windows ZIP."""
import hashlib
import re
import sys
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

repo = Path(__file__).resolve().parents[1]
meta = dict(re.findall(r"^(PKG_\w+):=(\S+)$", (repo / "Makefile").read_text(), re.M))
version = meta["PKG_VERSION"]
package = f"{meta['PKG_NAME']}-{version}-r{meta['PKG_RELEASE']}.apk"
bundle = f"VLAN-Manager-{version}-Windows.zip"
readme = (repo / "README.md").read_text(encoding="utf-8")
guide = (repo / "docs/installation.md").read_text(encoding="utf-8")
if (f"[v{version}]" not in readme or
        set(re.findall(r"luci-app-vlan-manager-[\d.]+-r\d+\.apk", guide)) != {package} or
        set(re.findall(r"VLAN-Manager-[\d.]+-Windows\.zip", guide)) != {bundle}):
    raise SystemExit("Update the release filenames in the guides.")
installer = (repo / "install.sh").read_bytes()
installer_hash = hashlib.sha256(installer).hexdigest()
installer_url = f"https://raw.githubusercontent.com/mrep1c/openwrt-vlan-manager/v{version}/install.sh"
command = next((line for line in readme.splitlines() if installer_url in line), "")
if (not command or command not in guide.splitlines() or installer_hash not in command
        or f"version={version}\nrelease={meta['PKG_RELEASE']}\n" not in installer.decode()):
    raise SystemExit("Check the installer version, URL and pinned SHA-256 in both guides.")
print("PASS release filenames and one-command installer", package, bundle)
if len(sys.argv) == 1:
    sys.exit()
apk = Path(sys.argv[1]).resolve()
if apk.name != package or not apk.is_file():
    raise SystemExit("Pass the APK verified by build.sh for this version.")


def checksum(name, data):
    return hashlib.sha256(data).hexdigest() + "  " + name + "\n"


files = {}
for name in ("Install.cmd", "Install-VLAN-Manager.ps1", "LICENSE", "README.md",
             "CONTRIBUTING.md", "docs/installation.md", "docs/operations.md"):
    data = (repo / name).read_bytes()
    if name.endswith((".ps1", ".cmd")):
        data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    files[name] = data
files[package] = apk.read_bytes()
apk_hash = checksum(package, files[package])
if "--release" in sys.argv[2:] and f"digest={apk_hash.split()[0]}\n" not in installer.decode():
    raise SystemExit("The published installer must pin this exact release APK.")
files["SHA256SUMS"] = apk_hash.encode()
output = apk.with_name(bundle)
with ZipFile(output, "w", ZIP_DEFLATED) as z:
    for name, data in files.items():
        z.writestr(name, data)
with ZipFile(output) as z:
    if z.namelist() != list(files) or any(z.read(name) != data for name, data in files.items()):
        raise SystemExit("Archive verification failed.")
sums = apk_hash + checksum(bundle, output.read_bytes())
apk.with_name("SHA256SUMS").write_bytes(sums.encode())
print("PASS ZIP file list, contents and APK checksum")
print(sums, end="")
