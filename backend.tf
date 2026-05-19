# ─────────────────────────────────────────────────────────────
# Instance Group: 3 LAMP backend'а
# ─────────────────────────────────────────────────────────────

locals {
  backend_count = 3
  backend_base  = 721 # 721, 722, 723
}

resource "proxmox_virtual_environment_container" "backend" {
  count = local.backend_count

  vm_id     = local.backend_base + count.index
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "LAMP backend ${count.index + 1}"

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
    size         = 4
  }

  network_interface {
    name   = "eth0"
    bridge = "vmbr10"
  }

  initialization {
    hostname = "backend-${count.index + 1}"

    ip_config {
      ipv4 {
        address = "192.168.10.${21 + count.index}/24"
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

# Установка LAMP и стартовой страницы на каждый backend
resource "null_resource" "backend_configure" {
  count = local.backend_count

  triggers = {
    container_id = proxmox_virtual_environment_container.backend[count.index].id
  }

  connection {
    type  = "ssh"
    host  = "192.168.1.147"
    user  = "root"
    agent = true
  }

  provisioner "remote-exec" {
    inline = [
      # LAMP: Apache + PHP + MariaDB
      "pct exec ${local.backend_base + count.index} -- bash -c 'DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq apache2 php libapache2-mod-php mariadb-server'",

      # Override systemd-юнита Apache: отключаем namespace-опции,
      # которые не работают в LXC даже на привилегированных контейнерах
      "pct exec ${local.backend_base + count.index} -- mkdir -p /etc/systemd/system/apache2.service.d",
      "pct exec ${local.backend_base + count.index} -- bash -c 'cat > /etc/systemd/system/apache2.service.d/override.conf <<EOF\n[Service]\nPrivateTmp=no\nProtectSystem=no\nProtectHome=no\nPrivateDevices=no\nNoNewPrivileges=no\nEOF'",
      "pct exec ${local.backend_base + count.index} -- systemctl daemon-reload",

      # Стартовая страница со ссылкой на картинку и именем хоста
      "pct exec ${local.backend_base + count.index} -- bash -c 'cat > /var/www/html/index.php <<EOF\n<!DOCTYPE html>\n<html>\n<head><title>backend-${count.index + 1}</title></head>\n<body style=\"font-family:sans-serif;text-align:center;padding:40px;\">\n<h1>Backend: <?= gethostname() ?></h1>\n<p>Server time: <?= date(\"Y-m-d H:i:s\") ?></p>\n<img src=\"/picture.webp\" style=\"max-width:600px;\">\n</body>\n</html>\nEOF'",

      "pct exec ${local.backend_base + count.index} -- rm -f /var/www/html/index.html",
      "pct exec ${local.backend_base + count.index} -- systemctl restart apache2",
    ]
  }
}
