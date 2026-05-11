variable "pve_endpoint" {
  description = "URL Proxmox API"
  type        = string
}

variable "pve_api_token" {
  description = "API token в формате USER@REALM!TOKENID=UUID"
  type        = string
  sensitive   = true
}

variable "pve_node" {
  description = "Имя ноды Proxmox"
  type        = string
  default     = "homelab"
}

variable "pve_pool" {
  description = "Pool для учебных ресурсов"
  type        = string
  default     = "shclopro-25"
}

variable "lxc_template" {
  description = "LXC template для контейнеров"
  type        = string
  default     = "local:vztmpl/debian-12-standard_12.12-1_amd64.tar.zst"
}

variable "ssh_public_key" {
  description = "Публичный SSH-ключ для доступа к контейнерам"
  type        = string
}
