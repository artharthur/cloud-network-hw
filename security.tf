# ─────────────────────────────────────────────────────────────
# ДЗ 3: Безопасность в облачных провайдерах
# - "KMS": зашифрованный openssl'ом файл в bucket
# - HTTPS: самоподписанный сертификат + static site
# ─────────────────────────────────────────────────────────────

resource "null_resource" "storage_security" {
  triggers = {
    container_id = proxmox_virtual_environment_container.storage.id
    encrypted    = filesha256("${path.module}/files/picture.webp.enc")
  }

  connection {
    type  = "ssh"
    host  = "192.168.1.147"
    user  = "root"
    agent = true
  }

  # 1. Загрузка зашифрованной картинки на ноду
  provisioner "file" {
    source      = "${path.module}/files/picture.webp.enc"
    destination = "/tmp/picture.webp.enc"
  }

  # 2. Кладём зашифрованный файл в bucket-storage и генерируем
  #    самоподписанный TLS-сертификат
  provisioner "remote-exec" {
    inline = [
      # Зашифрованный объект — кладётся как есть, без ключа не читается
      "pct push 720 /tmp/picture.webp.enc /var/www/html/picture.webp.enc",
      "pct exec 720 -- chown www-data:www-data /var/www/html/picture.webp.enc",
      "rm /tmp/picture.webp.enc",

      # Создаём самоподписанный сертификат на 365 дней
      "pct exec 720 -- mkdir -p /etc/nginx/ssl",
      "pct exec 720 -- openssl req -x509 -nodes -days 365 -newkey rsa:2048 -subj '/CN=storage.local' -keyout /etc/nginx/ssl/storage.key -out /etc/nginx/ssl/storage.crt",

      # Статический сайт
      "pct exec 720 -- bash -c 'cat > /var/www/html/index.html <<EOF\n<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <title>Storage — encrypted bucket</title>\n</head>\n<body style=\"font-family:sans-serif;max-width:720px;margin:40px auto;padding:0 20px;\">\n  <h1>Cloud Storage Bucket</h1>\n  <p>Этот хост имитирует bucket из Object Storage. Раздаёт два объекта:</p>\n  <ul>\n    <li><a href=\"/picture.webp\">picture.webp</a> — оригинал (public)</li>\n    <li><a href=\"/picture.webp.enc\">picture.webp.enc</a> — версия, зашифрованная KMS-ключом (AES-256-CBC)</li>\n  </ul>\n  <p>Страница доступна по HTTPS с самоподписанным сертификатом.</p>\n  <img src=\"/picture.webp\" style=\"max-width:100%;\">\n</body>\n</html>\nEOF'",

      # Конфиг nginx: 80 + 443
      "pct exec 720 -- bash -c 'cat > /etc/nginx/sites-available/default <<EOF\nserver {\n    listen 80 default_server;\n    listen [::]:80 default_server;\n    root /var/www/html;\n    index index.html;\n    server_name _;\n    location / { try_files \\$uri \\$uri/ =404; }\n}\n\nserver {\n    listen 443 ssl default_server;\n    listen [::]:443 ssl default_server;\n    ssl_certificate     /etc/nginx/ssl/storage.crt;\n    ssl_certificate_key /etc/nginx/ssl/storage.key;\n    root /var/www/html;\n    index index.html;\n    server_name _;\n    location / { try_files \\$uri \\$uri/ =404; }\n}\nEOF'",

      "pct exec 720 -- nginx -t",
      "pct exec 720 -- systemctl restart nginx",
    ]
  }
}
