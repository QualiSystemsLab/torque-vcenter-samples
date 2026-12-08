# Deploy a VM from an OVA/OVF at an HTTP(S) URL, then configure a Linux guest
# through cloud-init (VMware guestinfo datasource): user, password, SSH key,
# host name, static IP or DHCP.
#
# The runner pod downloads the OVA and streams its disks to ESXi, so the pod
# needs egress to the URL and to the ESXi hosts on port 443.
#
# Authentication: the grain lists a vSphere credential under `authentication:`,
# and Torque injects VSPHERE_USER / VSPHERE_PASSWORD / VSPHERE_SERVER.

terraform {
  required_version = ">= 1.3"
  required_providers {
    vsphere = {
      source  = "hashicorp/vsphere"
      version = "~> 2.6"
    }
    external = {
      source  = "hashicorp/external"
      version = "~> 2.3"
    }
  }
}

# The credential stores the server as a URL; the provider wants a host name.
data "external" "vsphere_env" {
  program = ["sh", "-c", "printf '{\"server\":\"%s\"}' \"$${VSPHERE_SERVER:-}\""]
}

locals {
  env_server   = replace(replace(trimsuffix(trimspace(data.external.vsphere_env.result.server), "/"), "https://", ""), "http://", "")
  vcenter_host = var.vcenter_server != "" ? var.vcenter_server : local.env_server
  folder       = trim(var.folder, "/") == "" ? null : trim(var.folder, "/")
  static_ip    = var.ip_address != ""
  dns_list     = compact(split(",", replace(var.dns_servers, " ", "")))

  # netplan v2. "match" avoids depending on the NIC's name (ens192, ens33, ...).
  nic_dhcp = {
    match = { name = "e*" }
    dhcp4 = true
  }
  nic_static = {
    match       = { name = "e*" }
    dhcp4       = false
    addresses   = ["${var.ip_address}/${var.ip_prefix_length}"]
    routes      = [{ to = "default", via = var.gateway }]
    nameservers = { addresses = length(local.dns_list) > 0 ? local.dns_list : ["8.8.8.8"] }
  }

  metadata = local.static_ip ? yamlencode({
    "instance-id"    = var.vm_name
    "local-hostname" = var.vm_name
    "network"        = { version = 2, ethernets = { primary = local.nic_static } }
    }) : yamlencode({
    "instance-id"    = var.vm_name
    "local-hostname" = var.vm_name
    "network"        = { version = 2, ethernets = { primary = local.nic_dhcp } }
  })

  # Built line by line: "#cloud-config" must start at column 0 or cloud-init
  # ignores the whole document. jsonencode() quotes each value (valid YAML),
  # so a password or key comment cannot break the structure.
  userdata = join("\n", concat(
    [
      "#cloud-config",
      "users:",
      "  - name: ${jsonencode(var.username)}",
      "    shell: /bin/bash",
      "    sudo: \"ALL=(ALL) NOPASSWD:ALL\"",
      "    groups: sudo",
      "    lock_passwd: ${var.password == ""}",
    ],
    trimspace(var.ssh_public_key) == "" ? [] : [
      "    ssh_authorized_keys:",
      "      - ${jsonencode(trimspace(var.ssh_public_key))}",
    ],
    var.password == "" ? [] : [
      "chpasswd:",
      "  expire: false",
      "  users:",
      "    - name: ${jsonencode(var.username)}",
      "      password: ${jsonencode(var.password)}",
      "      type: text",
    ],
    ["ssh_pwauth: ${var.password != ""}", ""],
  ))
}

provider "vsphere" {
  vsphere_server       = local.vcenter_host != "" ? local.vcenter_host : null
  allow_unverified_ssl = var.allow_unverified_ssl
}

data "vsphere_datacenter" "dc" {
  name = var.datacenter
}

data "vsphere_resource_pool" "pool" {
  name          = var.resource_pool
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_datastore" "ds" {
  name          = var.datastore
  datacenter_id = data.vsphere_datacenter.dc.id
}

# OVF deployment needs a concrete ESXi host to receive the disks.
data "vsphere_host" "host" {
  name          = var.host
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net" {
  name          = var.network
  datacenter_id = data.vsphere_datacenter.dc.id
}

resource "vsphere_virtual_machine" "vm" {
  name             = var.vm_name
  datacenter_id    = data.vsphere_datacenter.dc.id
  resource_pool_id = data.vsphere_resource_pool.pool.id
  datastore_id     = data.vsphere_datastore.ds.id
  host_system_id   = data.vsphere_host.host.id
  folder           = local.folder

  num_cpus = var.cpus
  memory   = var.memory_mb

  ovf_deploy {
    remote_ovf_url            = var.ova_url
    disk_provisioning         = "thin"
    allow_unverified_ssl_cert = var.allow_unverified_ssl
    # Map every network in the OVF to the selected port group.
    ovf_network_map = { for n in var.ovf_network_names : n => data.vsphere_network.net.id }
  }

  network_interface {
    network_id = data.vsphere_network.net.id
  }

  # Grow the first disk. 0 keeps the OVA's size.
  dynamic "disk" {
    for_each = var.disk_gb > 0 ? [var.disk_gb] : []
    content {
      label = "disk0"
      size  = disk.value
    }
  }

  # vSphere wants a CD-ROM on VMs that carry vApp properties.
  cdrom {
    client_device = true
  }

  extra_config = {
    "guestinfo.metadata"          = base64encode(local.metadata)
    "guestinfo.metadata.encoding" = "base64"
    "guestinfo.userdata"          = base64encode(local.userdata)
    "guestinfo.userdata.encoding" = "base64"
  }

  wait_for_guest_net_timeout = var.wait_for_ip_minutes

  lifecycle {
    precondition {
      condition     = !local.static_ip || var.gateway != ""
      error_message = "A static IP address needs a gateway."
    }
    # Bootstrap-only settings: changing them later must not replace the VM.
    ignore_changes = [ovf_deploy, extra_config, vapp]
  }
}
