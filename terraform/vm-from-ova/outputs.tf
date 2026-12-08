output "vm_name" {
  value = vsphere_virtual_machine.vm.name
}

output "vm_moid" {
  value = vsphere_virtual_machine.vm.moid
}

output "vm_uuid" {
  value = vsphere_virtual_machine.vm.uuid
}

output "ip_address" {
  value = vsphere_virtual_machine.vm.default_ip_address
}
