#!/usr/bin/env bash
# Build an unattended ESXi installer ISO from a stock ESXi ISO on a datastore.
#
#   1. download the stock ISO from the datastore (govc)
#   2. write a kickstart file (KS.CFG) from the inputs below
#   3. repack the ISO with KS.CFG inside and "ks=cdrom:/KS.CFG" on the boot line
#   4. upload the new ISO to the datastore
#
# Runs in the Torque agent's runner pod. vCenter access comes from the vSphere
# credential the grain lists under `authentication:` (VSPHERE_SERVER/USER/PASSWORD).
#
# Inputs (environment variables, set by the blueprint):
#   DATACENTER, SRC_DATASTORE, SRC_ISO_PATH   stock ESXi ISO
#   DST_DATASTORE, DST_ISO_PATH               where the unattended ISO goes
#   ESXI_HOSTNAME, ESXI_ROOT_PASSWORD
#   ESXI_IP, ESXI_NETMASK, ESXI_GATEWAY, ESXI_DNS   (ESXI_IP empty = DHCP)
#   ESXI_VLAN                                 management VLAN, 0 = none
#   ALLOW_LEGACY_CPU                          true = install on CPUs ESXi no longer supports (labs only)
# Output: writes "export iso_path=..." to $OUTPUTS_FILE (the blueprint sources it,
#         so Torque can read it as a grain output).
set -euo pipefail

say() { echo "[build-esxi-iso] $*"; }
die() { echo "[build-esxi-iso] ERROR: $*" >&2; exit 1; }

for v in DATACENTER SRC_DATASTORE SRC_ISO_PATH DST_DATASTORE DST_ISO_PATH ESXI_HOSTNAME ESXI_ROOT_PASSWORD; do
  [ -n "${!v:-}" ] || die "$v is empty"
done
[ -n "${VSPHERE_SERVER:-}" ] || die "VSPHERE_SERVER is not set - does the grain list the vSphere credential under authentication:?"
ESXI_VLAN="${ESXI_VLAN:-0}"

# ---- tools: govc + xorriso --------------------------------------------------
install_pkg() {
  local SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo"
  if command -v apt-get >/dev/null; then
    ($SUDO apt-get update -qq && DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -qq "$@") >/dev/null
  elif command -v apk >/dev/null; then $SUDO apk add --no-cache -q "$@"
  elif command -v dnf >/dev/null; then $SUDO dnf install -y -q "$@"
  elif command -v yum >/dev/null; then $SUDO yum install -y -q "$@"
  else die "no package manager found to install $*"; fi
}
command -v xorriso >/dev/null || { say "installing xorriso"; install_pkg xorriso; }
BIN="$(mktemp -d)"; export PATH="$BIN:$PATH"
if ! command -v govc >/dev/null; then
  say "installing govc"
  curl -fsSL https://github.com/vmware/govmomi/releases/latest/download/govc_Linux_x86_64.tar.gz | tar -xz -C "$BIN" govc
fi

export GOVC_URL="$VSPHERE_SERVER" GOVC_USERNAME="$VSPHERE_USER" GOVC_PASSWORD="$VSPHERE_PASSWORD"
export GOVC_DATACENTER="$DATACENTER"
# Mirrors the credential's "validate certificate" setting.
case "${VMWARE_VALIDATE_CERTS:-false}" in true|True|TRUE) export GOVC_INSECURE=false ;; *) export GOVC_INSECURE=true ;; esac
govc about >/dev/null || die "cannot log in to vCenter $VSPHERE_SERVER"

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK" "$BIN"' EXIT

# ---- 1. download ------------------------------------------------------------
say "downloading [$SRC_DATASTORE] $SRC_ISO_PATH"
govc datastore.download -ds "$SRC_DATASTORE" "$SRC_ISO_PATH" "$WORK/src.iso"
say "downloaded $(du -m "$WORK/src.iso" | cut -f1) MB"
xorriso -indev "$WORK/src.iso" -toc >/dev/null 2>&1 || die "$SRC_ISO_PATH is not a readable ISO"

# ---- 2. kickstart -----------------------------------------------------------
VLAN_ARG=""; [ "$ESXI_VLAN" != "0" ] && VLAN_ARG=" --vlanid=$ESXI_VLAN"
if [ -n "${ESXI_IP:-}" ]; then
  for v in ESXI_NETMASK ESXI_GATEWAY; do [ -n "${!v:-}" ] || die "$v is required with a static ESXI_IP"; done
  NET_LINE="network --bootproto=static --ip=$ESXI_IP --netmask=$ESXI_NETMASK --gateway=$ESXI_GATEWAY --hostname=$ESXI_HOSTNAME --nameserver=${ESXI_DNS:-8.8.8.8} --addvmportgroup=1$VLAN_ARG"
else
  NET_LINE="network --bootproto=dhcp --hostname=$ESXI_HOSTNAME --addvmportgroup=1$VLAN_ARG"
fi

LEGACY_POST=""
if [ "${ALLOW_LEGACY_CPU:-false}" = "true" ]; then
  # Keep the flag for every later boot of the installed host as well.
  LEGACY_POST='%post --interpreter=busybox --ignorefailure=true
for f in /vmfs/volumes/BOOTBANK1/boot.cfg /altbootbank/boot.cfg; do
  [ -f "$f" ] && sed -i "/^kernelopt=/{/allowLegacyCPU/!s/$/ allowLegacyCPU=true/}" "$f"
done
'
fi

cat > "$WORK/KS.CFG" <<EOF
vmaccepteula
rootpw $ESXI_ROOT_PASSWORD
install --firstdisk --overwritevmfs
$NET_LINE
reboot

$LEGACY_POST
%firstboot --interpreter=busybox
vim-cmd hostsvc/enable_ssh
vim-cmd hostsvc/start_ssh
esxcli system settings advanced set -o /UserVars/SuppressShellWarning -i 1
esxcli network firewall ruleset set -e true -r httpClient
EOF
say "kickstart network: $NET_LINE"

# ---- 3. repack ----------------------------------------------------------------
BOOT_SUFFIX=" ks=cdrom:/KS.CFG"
[ "${ALLOW_LEGACY_CPU:-false}" = "true" ] && BOOT_SUFFIX="$BOOT_SUFFIX allowLegacyCPU=true"

extract() {  # extract the first of the given ISO paths that exists -> prints the path used
  local out="$1"; shift
  for p in "$@"; do
    rm -f "$out"
    xorriso -osirrox on -indev "$WORK/src.iso" -extract "$p" "$out" >/dev/null 2>&1 || true
    [ -s "$out" ] && { echo "$p"; return 0; }
  done
  return 1
}
BIOS_CFG=$(extract "$WORK/bios.cfg" /boot.cfg /BOOT.CFG) || die "no boot.cfg in the ISO - is this an ESXi installer ISO?"
EFI_CFG=$(extract "$WORK/efi.cfg" /efi/boot/boot.cfg /EFI/BOOT/BOOT.CFG) || EFI_CFG=""

UPDATES=(-update "$WORK/bios.cfg" "$BIOS_CFG")
[ -n "$EFI_CFG" ] && UPDATES+=(-update "$WORK/efi.cfg" "$EFI_CFG")
for cfg in "$WORK/bios.cfg" ${EFI_CFG:+"$WORK/efi.cfg"}; do
  grep -q '^kernelopt=' "$cfg" || die "no kernelopt= line in $cfg"
  sed -i "/^kernelopt=/{/ks=/!s|\$|$BOOT_SUFFIX|}" "$cfg"
  say "$(basename "$cfg"): $(grep '^kernelopt=' "$cfg")"
done

xorriso -indev "$WORK/src.iso" -outdev "$WORK/esxi-ks.iso" -boot_image any replay -pathspecs on \
  "${UPDATES[@]}" -update "$WORK/KS.CFG" /KS.CFG -commit >/dev/null 2>&1 || die "xorriso repack failed"
[ -s "$WORK/esxi-ks.iso" ] || die "repacked ISO is empty"
say "repacked ISO: $(du -m "$WORK/esxi-ks.iso" | cut -f1) MB"

# ---- 4. upload ----------------------------------------------------------------
DST_DIR=$(dirname "$DST_ISO_PATH")
[ "$DST_DIR" != "." ] && govc datastore.mkdir -ds "$DST_DATASTORE" -p "$DST_DIR"
say "uploading to [$DST_DATASTORE] $DST_ISO_PATH"
govc datastore.upload -ds "$DST_DATASTORE" "$WORK/esxi-ks.iso" "$DST_ISO_PATH"

echo "export iso_path='$DST_ISO_PATH'" >> "${OUTPUTS_FILE:-/dev/null}"
say "done: [$DST_DATASTORE] $DST_ISO_PATH"
