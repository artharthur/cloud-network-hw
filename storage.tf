# ─────────────────────────────────────────────────────────────
# Storage: nginx со статикой (аналог Object Storage)
# ─────────────────────────────────────────────────────────────

resource "proxmox_virtual_environment_container" "storage" {
  vm_id     = 720
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "Static storage: nginx serves picture.webp"

  operating_system {
    template_file_id = var.lxc_template
    type             = "debian"
  }

  cpu {
    cores = 1
  }

  memory {
    dedicated = 256
  }

  disk {
    datastore_id = "local-lvm"
    size         = 4
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr10"
  }

  initialization {
    hostname = "storage"

    ip_config {
      ipv4 {
        address = "192.168.10.20/24"
        gateway = "192.168.10.254"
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

# Установка nginx и загрузка картинки внутрь контейнера
resource "null_resource" "storage_configure" {
  triggers = {
    container_id = proxmox_virtual_environment_container.storage.id
    picture_hash = filesha256("${path.module}/files/picture.webp")
  }

  connection {
    type  = "ssh"
    host  = "192.168.1.147"
    user  = "root"
    agent = true
  }

  # 1. Установить nginx
  provisioner "remote-exec" {
    inline = [
      "pct exec 720 -- bash -c 'DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq nginx'",
    ]
  }

  # 2. Залить картинку из files/picture.webp на ноду, потом внутрь контейнера
  provisioner "file" {
    source      = "${path.module}/files/picture.webp"
    destination = "/tmp/picture.webp"
  }

  provisioner "remote-exec" {
    inline = [
      "pct push 720 /tmp/picture.webp /var/www/html/picture.webp",
      "pct exec 720 -- chown www-data:www-data /var/www/html/picture.webp",
      "pct exec 720 -- systemctl restart nginx",
      "rm /tmp/picture.webp",
    ]
  }
}
