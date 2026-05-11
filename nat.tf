resource "proxmox_virtual_environment_container" "nat" {
  vm_id     = 710
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "NAT instance: 192.168.10.254 / 192.168.20.1"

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

  # eth0 — публичная подсеть, .254
  network_interface {
    name        = "eth0"
    bridge      = "vmbr10"
  }

  # eth1 — приватная подсеть, .1 (шлюз для private)
  network_interface {
    name        = "eth1"
    bridge      = "vmbr20"
  }

  # eth2 — выход в LAN для доступа в интернет
  network_interface {
    name        = "eth2"
    bridge      = "vmbr0"
  }

  initialization {
    hostname = "nat-instance"

    ip_config {
      ipv4 {
        address = "192.168.10.254/24"
      }
    }
    ip_config {
      ipv4 {
        address = "192.168.20.1/24"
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
resource "null_resource" "nat_configure" {
  # Перезапускать настройку, если контейнер пересоздан
  triggers = {
    container_id = proxmox_virtual_environment_container.nat.id
  }

  connection {
    type        = "ssh"
    host        = "192.168.1.147"
    user        = "root"
    agent       = true
  }

  provisioner "remote-exec" {
    inline = [
      "pct exec 710 -- bash -c 'echo net.ipv4.ip_forward=1 > /etc/sysctl.d/99-nat.conf && sysctl -p /etc/sysctl.d/99-nat.conf'",
      "pct exec 710 -- bash -c 'DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq iptables iptables-persistent'",
      "pct exec 710 -- iptables -t nat -A POSTROUTING -s 192.168.10.0/24 -o eth2 -j MASQUERADE",
      "pct exec 710 -- iptables -t nat -A POSTROUTING -s 192.168.20.0/24 -o eth2 -j MASQUERADE",
      "pct exec 710 -- iptables -A FORWARD -i eth0 -o eth2 -j ACCEPT",
      "pct exec 710 -- iptables -A FORWARD -i eth2 -o eth0 -m state --state RELATED,ESTABLISHED -j ACCEPT",
      "pct exec 710 -- iptables -A FORWARD -i eth1 -o eth2 -j ACCEPT",
      "pct exec 710 -- iptables -A FORWARD -i eth2 -o eth1 -m state --state RELATED,ESTABLISHED -j ACCEPT",
      "pct exec 710 -- netfilter-persistent save",
    ]
  }
}
