# Clone a VM from a vCenter VM template, with optional Linux guest customization
# (hostname + static IP or DHCP).
#
# Authentication: the Torque grain lists a vSphere credential under
# `authentication:`. Torque then injects VSPHERE_USER / VSPHERE_PASSWORD /
# VSPHERE_SERVER into the runner, and the vSphere provider reads them.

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

# A Torque vSphere credential stores the server as a URL (https://vcenter.example.com),
# but the vSphere provider wants a bare host name. Read the injected variable and
# strip the scheme. var.vcenter_server, when set, wins.
data "external" "vsphere_env" {
  program = ["sh", "-c", "printf '{\"server\":\"%s\"}' \"$${VSPHERE_SERVER:-}\""]
}

locals {
  env_server   = replace(replace(trimsuffix(trimspace(data.external.vsphere_env.result.server), "/"), "https://", ""), "http://", "")
  vcenter_host = var.vcenter_server != "" ? var.vcenter_server : local.env_server
  folder       = trim(var.folder, "/") == "" ? null : trim(var.folder, "/")
  static_ip    = var.ip_address != ""
}

provider "vsphere" {
  vsphere_server       = local.vcenter_host != "" ? local.vcenter_host : null
  allow_unverified_ssl = var.allow_unverified_ssl
}

data "vsphere_datacenter" "dc" {
  name = var.datacenter
}

# "Cluster/Resources" for a cluster, "<host>/Resources" for a standalone host,
# or the path of any resource pool. The vcenter input source lists them.
data "vsphere_resource_pool" "pool" {
  name          = var.resource_pool
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_datastore" "ds" {
  name          = var.datastore
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net" {
  name          = var.network
  datacenter_id = data.vsphere_datacenter.dc.id
}

# Template name, or its path under the datacenter's VM folder
# (e.g. "Templates/ubuntu-24.04").
data "vsphere_virtual_machine" "template" {
  name          = var.template
  datacenter_id = data.vsphere_datacenter.dc.id
}

resource "vsphere_virtual_machine" "vm" {
  name             = var.vm_name
  resource_pool_id = data.vsphere_resource_pool.pool.id
  datastore_id     = data.vsphere_datastore.ds.id
  folder           = local.folder

  num_cpus  = var.cpus
  memory    = var.memory_mb
  guest_id  = data.vsphere_virtual_machine.template.guest_id
  firmware  = data.vsphere_virtual_machine.template.firmware
  scsi_type = data.vsphere_virtual_machine.template.scsi_type

  network_interface {
    network_id   = data.vsphere_network.net.id
    adapter_type = data.vsphere_virtual_machine.template.network_interface_types[0]
  }

  disk {
    label            = "disk0"
    size             = max(var.disk_gb, data.vsphere_virtual_machine.template.disks[0].size)
    thin_provisioned = data.vsphere_virtual_machine.template.disks[0].thin_provisioned
    eagerly_scrub    = data.vsphere_virtual_machine.template.disks[0].eagerly_scrub
  }

  # Templates made from an OVA often carry vApp properties, which vSphere
  # delivers through a CD-ROM. Add one only when the template needs it.
  dynamic "cdrom" {
    for_each = length(data.vsphere_virtual_machine.template.vapp_transport) > 0 ? [1] : []
    content {
      client_device = true
    }
  }

  clone {
    template_uuid = data.vsphere_virtual_machine.template.id

    # Linux guest customization needs VMware Tools (or open-vm-tools) in the template.
    dynamic "customize" {
      for_each = var.customize ? [1] : []
      content {
        linux_options {
          host_name = var.hostname != "" ? var.hostname : var.vm_name
          domain    = var.domain
        }
        network_interface {
          ipv4_address = local.static_ip ? var.ip_address : null
          ipv4_netmask = local.static_ip ? var.ip_prefix_length : null
        }
        ipv4_gateway    = local.static_ip ? var.gateway : null
        dns_server_list = local.static_ip ? compact(split(",", replace(var.dns_servers, " ", ""))) : null
      }
    }
  }

  wait_for_guest_net_timeout = var.wait_for_ip_minutes

  lifecycle {
    precondition {
      condition     = !local.static_ip || var.gateway != ""
      error_message = "A static IP address needs a gateway."
    }
  }
}
