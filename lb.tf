# ─────────────────────────────────────────────────────────────
# Network Load Balancer: HAProxy перед instance group
# ─────────────────────────────────────────────────────────────

resource "proxmox_virtual_environment_container" "lb" {
  vm_id     = 724
  node_name = var.pve_node
  pool_id   = var.pve_pool

  description = "HAProxy load balancer (L4/L7) для backend'ов"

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

  # eth0 — публичная подсеть, общается с backend'ами
  network_interface {
    name   = "eth0"
    bridge = "vmbr10"
  }

  # eth1 — LAN, чтобы открыть в браузере с Mac
  network_interface {
    name   = "eth1"
    bridge = "vmbr0"
  }

  initialization {
    hostname = "lb"

    ip_config {
      ipv4 {
        address = "192.168.10.30/24"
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

resource "null_resource" "lb_configure" {
  triggers = {
    container_id = proxmox_virtual_environment_container.lb.id
    # Перенакатывать, если поменялся список backend'ов
    backends = join(",", proxmox_virtual_environment_container.backend[*].vm_id)
  }

  connection {
    type  = "ssh"
    host  = "192.168.1.147"
    user  = "root"
    agent = true
  }

  # apparmor unconfined нужен для haproxy в LXC, иначе systemd не даёт mount namespace
  provisioner "remote-exec" {
    inline = [
      "grep -q 'lxc.apparmor.profile: unconfined' /etc/pve/lxc/724.conf || { pct stop 724; echo 'lxc.apparmor.profile: unconfined' >> /etc/pve/lxc/724.conf; pct start 724; sleep 5; }",
    ]
  }

  provisioner "remote-exec" {
    inline = [
      "pct exec 724 -- bash -c 'DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq haproxy'",

      # HAProxy конфиг: HTTP-балансировка с health-check на каждый backend
      "pct exec 724 -- bash -c 'cat > /etc/haproxy/haproxy.cfg <<EOF\nglobal\n    log /dev/log local0\n    daemon\n    maxconn 256\n\ndefaults\n    log     global\n    mode    http\n    option  httplog\n    option  dontlognull\n    option  http-server-close\n    option  forwardfor\n    timeout connect 5s\n    timeout client  30s\n    timeout server  30s\n    retries 3\n\nfrontend http_front\n    bind *:80\n    acl is_static path_beg /picture\n    use_backend static_back if is_static\n    default_backend http_back\n    stats uri /haproxy?stats\n\nbackend static_back\n    server storage 192.168.10.20:80 check\n\nbackend http_back\n    balance roundrobin\n    option httpchk GET /\n    http-check expect status 200\n    server backend-1 192.168.10.21:80 check inter 2s fall 2 rise 2\n    server backend-2 192.168.10.22:80 check inter 2s fall 2 rise 2\n    server backend-3 192.168.10.23:80 check inter 2s fall 2 rise 2\nEOF'",

      "pct exec 724 -- systemctl restart haproxy",
      "pct exec 724 -- systemctl is-active haproxy",
    ]
  }
}
