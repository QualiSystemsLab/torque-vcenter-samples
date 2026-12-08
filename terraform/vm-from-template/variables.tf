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
  type = string
}

variable "network" {
  description = "Port group name."
  type        = string
}

variable "folder" {
  description = "VM folder path under the datacenter. Empty or / for the root."
  type        = string
  default     = ""
}

variable "template" {
  description = "VM template name or path."
  type        = string
}

variable "vm_name" {
  type = string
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
  description = "Disk size. Never smaller than the template's disk."
  type        = number
  default     = 0
}

variable "customize" {
  description = "Apply Linux guest customization (hostname, network)."
  type        = bool
  default     = true
}

variable "hostname" {
  description = "Guest host name. Defaults to the VM name."
  type        = string
  default     = ""
}

variable "domain" {
  type    = string
  default = "local"
}

variable "ip_address" {
  description = "Static IPv4 address. Empty for DHCP."
  type        = string
  default     = ""
}

variable "ip_prefix_length" {
  type    = number
  default = 24
}

variable "gateway" {
  type    = string
  default = ""
}

variable "dns_servers" {
  description = "Comma-separated DNS servers (static IP only)."
  type        = string
  default     = ""
}

variable "wait_for_ip_minutes" {
  description = "Minutes to wait for the guest to report an IP address. 0 to skip."
  type        = number
  default     = 10
}
