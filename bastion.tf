resource "proxmox_virtual_environment_container" "bastion" {
  vm_id     = 711
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "Bastion: SSH entry point, public subnet"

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

  # eth0 — публичная подсеть
  network_interface {
    name   = "eth0"
    bridge = "vmbr10"
  }

  # eth1 — LAN для SSH с Mac
  network_interface {
    name   = "eth1"
    bridge = "vmbr0"
  }

  initialization {
    hostname = "bastion"

    ip_config {
      ipv4 {
        address = "192.168.10.10/24"
        gateway = "192.168.10.254"
      }
    }
    ip_config {
      ipv4 {
        address = "dhcp"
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
