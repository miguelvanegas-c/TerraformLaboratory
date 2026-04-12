output "nic_ids" {
  value = azurerm_network_interface.nic[*].id
}
output "vm_names" {
  value = azurerm_linux_virtual_machine.vm[*].name
}