variable "vcenter_server" {
  description = "vCenter host name. Leave empty to use the server of the Torque vSphere credential."
  type        = string
  default     = ""
}

variable "allow_unverified_ssl" {
  description = "Accept a self-signed vCenter certificate."
  type        = bool
  default     = true
}

variable "datacenter" {
  type = string
}

variable "resource_pool" {
  description = "Cluster/Resources, <esxi-host>/Resources, or a resource pool path."
  type        = string
}

variable "datastore" {
  description = "Datastore for the VM's disk."
  type        = string
}

variable "network" {
  description = "Port group name."
  type        = string
}

variable "folder" {
  type    = string
  default = ""
}

variable "iso_datastore" {
  description = "Datastore holding the ISO. Empty = same as var.datastore."
  type        = string
  default     = ""
}

variable "iso_path" {
  description = "ISO path on the datastore, e.g. ISO/ubuntu-24.04-live-server-amd64.iso."
  type        = string
}

variable "vm_name" {
  type = string
}

variable "guest_id" {
  description = "vSphere guest OS identifier, e.g. ubuntu64Guest, rhel9_64Guest, windows2019srv_64Guest, vmkernel7Guest."
  type        = string
  default     = "otherLinux64Guest"
}

variable "firmware" {
  type    = string
  default = "efi"
  validation {
    condition     = contains(["efi", "bios"], var.firmware)
    error_message = "firmware must be efi or bios."
  }
}

variable "cpus" {
  type    = number
  default = 2
}

variable "memory_mb" {
  type    = number
  default = 4096
}

variable "disk_gb" {
  type    = number
  default = 40
}

variable "network_adapter_type" {
  type    = string
  default = "vmxnet3"
}

variable "nested_hv_enabled" {
  description = "Expose hardware virtualization to the guest (needed for nested ESXi)."
  type        = bool
  default     = false
}

variable "wait_for_ip_minutes" {
  description = "Minutes to wait for the guest to report an IP. 0 = don't wait."
  type        = number
  default     = 0
}
