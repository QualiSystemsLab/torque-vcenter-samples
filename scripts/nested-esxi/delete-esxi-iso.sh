#!/usr/bin/env bash
# Remove the unattended ESXi ISO that build-esxi-iso.sh uploaded.
# Inputs: DATACENTER, DST_DATASTORE, DST_ISO_PATH (+ the vSphere credential).
set -uo pipefail

BIN="$(mktemp -d)"; export PATH="$BIN:$PATH"; trap 'rm -rf "$BIN"' EXIT
command -v govc >/dev/null || curl -fsSL https://github.com/vmware/govmomi/releases/latest/download/govc_Linux_x86_64.tar.gz | tar -xz -C "$BIN" govc

export GOVC_URL="$VSPHERE_SERVER" GOVC_USERNAME="$VSPHERE_USER" GOVC_PASSWORD="$VSPHERE_PASSWORD" GOVC_DATACENTER="$DATACENTER"
case "${VMWARE_VALIDATE_CERTS:-false}" in true|True|TRUE) export GOVC_INSECURE=false ;; *) export GOVC_INSECURE=true ;; esac

if govc datastore.ls -ds "$DST_DATASTORE" "$DST_ISO_PATH" >/dev/null 2>&1; then
  govc datastore.rm -ds "$DST_DATASTORE" "$DST_ISO_PATH" && echo "deleted [$DST_DATASTORE] $DST_ISO_PATH"
else
  echo "[$DST_DATASTORE] $DST_ISO_PATH not found - nothing to delete"
fi
