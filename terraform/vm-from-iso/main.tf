# Create an empty VM that boots from an ISO file already on a datastore.
# Used for OS installs (manual or unattended) and, with nested_hv_enabled, for
# nested ESXi hosts.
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
  iso_ds       = var.iso_datastore != "" ? var.iso_datastore : var.datastore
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

data "vsphere_datastore" "iso_ds" {
  name          = local.iso_ds
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net" {
  name          = var.network
  datacenter_id = data.vsphere_datacenter.dc.id
}

resource "vsphere_virtual_machine" "vm" {
  name             = var.vm_name
  resource_pool_id = data.vsphere_resource_pool.pool.id
  datastore_id     = data.vsphere_datastore.ds.id
  folder           = local.folder

  guest_id          = var.guest_id
  firmware          = var.firmware
  num_cpus          = var.cpus
  memory            = var.memory_mb
  nested_hv_enabled = var.nested_hv_enabled

  network_interface {
    network_id   = data.vsphere_network.net.id
    adapter_type = var.network_adapter_type
  }

  disk {
    label            = "disk0"
    size             = var.disk_gb
    thin_provisioned = true
  }

  cdrom {
    datastore_id = data.vsphere_datastore.iso_ds.id
    path         = var.iso_path
  }

  # 0 = don't wait (an installer has no guest tools yet). Set it when the
  # installed OS reports its IP, as ESXi does.
  wait_for_guest_net_timeout = var.wait_for_ip_minutes
  wait_for_guest_ip_timeout  = var.wait_for_ip_minutes
  # ESXi's guest info reports its IP but no routes, so the provider's default
  # "routable IP" check would wait forever.
  wait_for_guest_net_routable = false

  lifecycle {
    # The installer may eject the ISO; don't fight it on later updates.
    ignore_changes = [cdrom]
  }
}
