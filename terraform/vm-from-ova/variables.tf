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

variable "host" {
  description = "ESXi host (name as shown in vCenter) that receives the OVF disks. Must belong to the resource pool's cluster."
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
  type    = string
  default = ""
}

variable "ova_url" {
  description = "HTTP(S) URL of the OVA or OVF."
  type        = string
}

variable "ovf_network_names" {
  description = "Network names declared in the OVF, all mapped to var.network."
  type        = list(string)
  default     = ["VM Network"]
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
  description = "Resize the first disk. 0 keeps the OVA's size."
  type        = number
  default     = 0
}

variable "username" {
  type    = string
  default = "torque"
}

variable "password" {
  description = "Password for the user. Empty disables password login."
  type        = string
  default     = ""
  sensitive   = true
}

variable "ssh_public_key" {
  type    = string
  default = ""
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
  type    = string
  default = ""
}

variable "wait_for_ip_minutes" {
  type    = number
  default = 15
}
