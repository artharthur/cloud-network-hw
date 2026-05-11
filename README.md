# Домашнее задание «Организация сети»

ДЗ из блока «Организация проекта при помощи облачных провайдеров». По условию задание выполняется в Yandex Cloud, но т.к. YC-аккаунта нет, инфраструктура развёрнута на локальном Proxmox VE с воспроизведением той же архитектуры через Terraform.

## Что сделано

Развёрнута сетевая архитектура из задания:

- одна "VPC" (логически — отдельный Resource Pool в Proxmox);
- публичная подсеть `192.168.10.0/24`;
- приватная подсеть `192.168.20.0/24`;
- NAT-инстанс с адресом `192.168.10.254`, выполняющий MASQUERADE для обеих подсетей;
- bastion в публичной подсети с доступом снаружи;
- приватная VM без публичного IP, с маршрутом по умолчанию через NAT-инстанс (это аналог `route table` из YC).

Все ресурсы Proxmox описаны в Terraform, NAT-правила также накатываются через `null_resource` + `remote-exec`, т.е. стенд воспроизводится с нуля одной командой `terraform apply`.

## Соответствие сущностей YC → Proxmox

| Сущность в задании (YC)               | Реализация на Proxmox                                  |
|---------------------------------------|--------------------------------------------------------|
| VPC network                           | Resource Pool `shclopro-25` + договорённость           |
| Subnet `public` 192.168.10.0/24       | Linux Bridge `vmbr10` (без аплинка)                    |
| Subnet `private` 192.168.20.0/24      | Linux Bridge `vmbr20` (без аплинка)                    |
| NAT-инстанс из `fd80mrhj8fl2oe87o4e1` | LXC Debian 12 + `ip_forward` + iptables MASQUERADE     |
| Public VM с публичным IP              | LXC bastion с интерфейсом в LAN (для SSH с Mac)        |
| Private VM                            | LXC, default gateway = NAT-инстанс                     |
| Route table → 0.0.0.0/0 на NAT        | Default route внутри приватной VM                      |

## Структура репозитория

```
.
├── providers.tf       # провайдер bpg/proxmox
├── variables.tf       # переменные
├── terraform.tfvars   # значения (в .gitignore — содержит API-токен)
├── nat.tf             # NAT-инстанс + настройка iptables через remote-exec
├── bastion.tf         # bastion
├── private-vm.tf      # приватная VM
├── .gitignore
└── docs/              # скриншоты проверок
```

`terraform.tfvars` в репозиторий не входит. Пример содержимого:

```hcl
pve_endpoint   = "https://<PROXMOX_IP>:8006/"
pve_api_token  = "terraform@pve!provider=<UUID>"
ssh_public_key = "ssh-ed25519 AAAA..."
```

## Развёртывание

```bash
terraform init
terraform plan
terraform apply
```

После apply в Proxmox создаются три LXC:

- `710 (nat-instance)` — три интерфейса: `192.168.10.254`, `192.168.20.1`, DHCP в LAN для выхода в интернет;
- `711 (bastion)` — `192.168.10.10` + DHCP в LAN для SSH с рабочей машины;
- `712 (private-vm)` — `192.168.20.10`, шлюз по умолчанию `192.168.20.1`.

iptables-правила на NAT-инстансе накатываются автоматически через `null_resource.nat_configure` (см. `nat.tf`) и сохраняются через `iptables-persistent` — переживают перезагрузку контейнера.

## Проверки

### 1. Pool и контейнеры в Proxmox

Три учебных LXC в pool `shclopro-25`:

![pool](docs/01-proxmox-pool.png)

### 2. Изолированные bridges для учебных подсетей

`vmbr10` (public) и `vmbr20` (private) подняты, без аплинка:

![bridges](docs/02-bridges.png)

### 3. NAT-инстанс: три интерфейса

eth0 в публичной подсети с адресом `.254`, eth1 в приватной с адресом `.1`, eth2 в LAN для выхода наружу:

![nat-interfaces](docs/03-nat-interfaces.png)

### 4. Правила NAT (iptables)

MASQUERADE для обеих подсетей + FORWARD-правила:

![nat-iptables](docs/04-nat-iptables.png)

### 5. Bastion имеет доступ в интернет через NAT

![bastion-ping](docs/05-bastion-ping.png)

### 6. Приватная VM: маршрут через NAT + доступ в интернет

`default via 192.168.20.1` — это аналог route table из YC. Пинг идёт через NAT-инстанс:

![private-vm](docs/06-private-vm-internet.png)

### 7. SSH-цепочка: Mac → bastion → private-vm → интернет

Финальная проверка из задания — подключение к приватной VM через bastion:

![ssh-chain](docs/07-ssh-chain.png)

## Особенности реализации

- LXC вместо полноценных VM выбран сознательно: быстрее стартуют, меньше ресурсов на хосте, для NAT-инстанса этого более чем достаточно.
- LXC создан **привилегированным** (`unprivileged = false` снят из-за ограничений API-токена `terraform@pve`), это позволяет управлять netfilter внутри контейнера без дополнительных capabilities.
- Bridge `vmbr10` и `vmbr20` создаются вручную через web-UI Proxmox, **не** через Terraform — это было осознанное решение: изменение сети ноды через Terraform несёт риск потери доступа к хосту при ошибке.
- В YC NAT-инстанс из образа `fd80mrhj8fl2oe87o4e1` уже преднастроен. Здесь — обычный Debian 12, поэтому добавлен отдельный шаг настройки через `null_resource` + `remote-exec`.
