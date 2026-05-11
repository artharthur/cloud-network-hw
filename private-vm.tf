resource "proxmox_virtual_environment_container" "private" {
  vm_id     = 712
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "Private VM: no public IP, internet via NAT"

  operating_system {
    template_file_id = var.lxc_template
    type             = "debian"
  }

  cpu {
    cores = 1
  }

  memory {
    dedicated = 512
  }

  disk {
    datastore_id = "local-lvm"
    size         = 8
  }

  # Единственный интерфейс — в приватной подсети
  network_interface {
    name   = "eth0"
    bridge = "vmbr20"
  }

  initialization {
    hostname = "private-vm"

    ip_config {
      ipv4 {
        address = "192.168.20.10/24"
        gateway = "192.168.20.1"   # default route через NAT-инстанс
      }
    }

    user_account {
      keys     = [var.ssh_public_key]
      password = "changeme"
    }
  }

  start_on_boot = true
  started       = true
}
