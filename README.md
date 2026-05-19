# Cloud Network HW — блок «Организация проекта при помощи облачных провайдеров»

Серия домашних заданий из курса Netology. По условию выполняются в Yandex Cloud,
но т.к. YC-аккаунта нет, инфраструктура развёрнута на локальном Proxmox VE с
воспроизведением архитектуры через Terraform.

## Содержание

- [ДЗ 1 — Организация сети](#дз-1--организация-сети)

---

## ДЗ 1 — Организация сети

ДЗ из блока «Организация проекта при помощи облачных провайдеров». По условию задание выполняется в Yandex Cloud, но т.к. YC-аккаунта нет, инфраструктура развёрнута на локальном Proxmox VE с воспроизведением той же архитектуры через Terraform.

### Что сделано

Развёрнута сетевая архитектура из задания:

- одна "VPC" (логически — отдельный Resource Pool в Proxmox);
- публичная подсеть `192.168.10.0/24`;
- приватная подсеть `192.168.20.0/24`;
- NAT-инстанс с адресом `192.168.10.254`, выполняющий MASQUERADE для обеих подсетей;
- bastion в публичной подсети с доступом снаружи;
- приватная VM без публичного IP, с маршрутом по умолчанию через NAT-инстанс (это аналог `route table` из YC).

Все ресурсы Proxmox описаны в Terraform, NAT-правила также накатываются через `null_resource` + `remote-exec`, т.е. стенд воспроизводится с нуля одной командой `terraform apply`.

### Соответствие сущностей YC → Proxmox

| Сущность в задании (YC)               | Реализация на Proxmox                                  |
|---------------------------------------|--------------------------------------------------------|
| VPC network                           | Resource Pool `shclopro-25` + договорённость           |
| Subnet `public` 192.168.10.0/24       | Linux Bridge `vmbr10` (без аплинка)                    |
| Subnet `private` 192.168.20.0/24      | Linux Bridge `vmbr20` (без аплинка)                    |
| NAT-инстанс из `fd80mrhj8fl2oe87o4e1` | LXC Debian 12 + `ip_forward` + iptables MASQUERADE     |
| Public VM с публичным IP              | LXC bastion с интерфейсом в LAN (для SSH с Mac)        |
| Private VM                            | LXC, default gateway = NAT-инстанс                     |
| Route table → 0.0.0.0/0 на NAT        | Default route внутри приватной VM                      |

### Развёртывание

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

### Проверки

#### 1. Pool и контейнеры в Proxmox

Три учебных LXC в pool `shclopro-25`:

![pool](docs/01-proxmox-pool.png)

#### 2. Изолированные bridges для учебных подсетей

`vmbr10` (public) и `vmbr20` (private) подняты, без аплинка:

![bridges](docs/02-bridges.png)

#### 3. NAT-инстанс: три интерфейса

eth0 в публичной подсети с адресом `.254`, eth1 в приватной с адресом `.1`, eth2 в LAN для выхода наружу:

![nat-interfaces](docs/03-nat-interfaces.png)

#### 4. Правила NAT (iptables)

MASQUERADE для обеих подсетей + FORWARD-правила:

![nat-iptables](docs/04-nat-iptables.png)

#### 5. Bastion имеет доступ в интернет через NAT

![bastion-ping](docs/05-bastion-ping.png)

#### 6. Приватная VM: маршрут через NAT + доступ в интернет

`default via 192.168.20.1` — это аналог route table из YC. Пинг идёт через NAT-инстанс:

![private-vm](docs/06-private-vm-internet.png)

#### 7. SSH-цепочка: Mac → bastion → private-vm → интернет

Финальная проверка из задания — подключение к приватной VM через bastion:

![ssh-chain](docs/07-ssh-chain.png)

### Особенности реализации

- LXC вместо полноценных VM выбран сознательно: быстрее стартуют, меньше ресурсов на хосте, для NAT-инстанса этого более чем достаточно.
- LXC создан **привилегированным** (`unprivileged = false` снят из-за ограничений API-токена `terraform@pve`), это позволяет управлять netfilter внутри контейнера без дополнительных capabilities.
- Bridge `vmbr10` и `vmbr20` создаются вручную через web-UI Proxmox, **не** через Terraform — это было осознанное решение: изменение сети ноды через Terraform несёт риск потери доступа к хосту при ошибке.
- В YC NAT-инстанс из образа `fd80mrhj8fl2oe87o4e1` уже преднастроен. Здесь — обычный Debian 12, поэтому добавлен отдельный шаг настройки через `null_resource` + `remote-exec`.

---

- [ДЗ 2 — Вычислительные мощности. Балансировщики нагрузки](#дз-2--вычислительные-мощности-балансировщики-нагрузки)

ДЗ продолжает развитие инфраструктуры из ДЗ 1: поверх существующей сети с NAT и
bastion разворачивается группа из трёх backend-серверов с LAMP, балансировщик
перед ними, и отдельный хост для статики (аналог Object Storage).

### Что сделано

- Развёрнут отдельный LXC `storage` с nginx, который раздаёт картинку из
  репозитория (`files/picture.webp`) — это аналог YC Object Storage с публично
  доступным файлом.
- Создана "Instance Group" из трёх одинаковых LAMP-серверов (Apache + PHP +
  MariaDB). Все три собираются из одного шаблонного блока в Terraform
  (`count = 3`) — изменение этого числа меняет размер группы. Стартовая
  PHP-страница выводит имя хоста, время и `<img>` со ссылкой на картинку.
- Поднят HAProxy в роли сетевого балансировщика (L4/L7). Включён health-check
  по HTTP (`option httpchk GET /`, `expect status 200`), backend, который
  перестаёт отвечать, автоматически выпадает из ротации.
- В качестве дополнительного задания (Application Load Balancer) тот же
  HAProxy маршрутизирует по path: запросы на `/picture.*` идут на storage,
  всё остальное — round-robin'ом на backend'ы. Это позволяет открывать LB
  с одной точки входа и получать страницы backend'ов с встроенной картинкой
  со storage.

### Соответствие сущностей YC → Proxmox

| Сущность в задании (YC)               | Реализация на Proxmox                                   |
|---------------------------------------|---------------------------------------------------------|
| Object Storage + public-file          | LXC `storage` с nginx, картинка в `/var/www/html/`      |
| Instance Group из LAMP-ВМ             | 3 LXC из шаблона через `count = 3` в Terraform          |
| Стартовый скрипт через `user_data`    | `null_resource` + `remote-exec` с инструкциями          |
| Health check                          | `option httpchk` в HAProxy backend                      |
| Network Load Balancer (NLB, L4)       | HAProxy в режиме HTTP (фактически L7)                   |
| Application Load Balancer (ALB, L7)   | HAProxy с ACL по path (`is_static path_beg /picture`)   |

### Адресация ДЗ 2

| LXC         | ID  | Адреса                              | Роль                                |
|-------------|-----|-------------------------------------|-------------------------------------|
| storage     | 720 | 192.168.10.20                       | nginx со статикой                   |
| backend-1   | 721 | 192.168.10.21                       | LAMP                                |
| backend-2   | 722 | 192.168.10.22                       | LAMP                                |
| backend-3   | 723 | 192.168.10.23                       | LAMP                                |
| lb          | 724 | 192.168.10.30 + DHCP в LAN          | HAProxy, точка входа для пользователя |

### Развёртывание

Те же команды, что в ДЗ 1 — Terraform-проект единый:

```bash
terraform init
terraform plan
terraform apply
```

`storage`, `backend[0..2]`, `lb` и сопутствующие `null_resource` накатываются
поверх ресурсов ДЗ 1. Картинка для storage берётся из `files/picture.webp`
(лежит в репозитории).

### Проверки

#### 1. Все контейнеры в pool `shclopro-25`

Видно ресурсы ДЗ 1 (710–712) и ДЗ 2 (720–724):

![pool-members](docs/hw2-01-pool-members.png)

#### 2. Storage отдаёт картинку по HTTP

С bastion делаем HTTP-запрос на storage. `200 OK`, `Content-Type: image/webp`:

![storage-http](docs/hw2-02-storage-http.png)

#### 3. Три backend'а отвечают каждый своим именем

Прямые запросы на каждый backend, не через LB:

![backends-direct](docs/hw2-03-backends-direct.png)

#### 4. Round-robin балансировки через LB

6 запросов подряд на LB, видно равномерное распределение по 1/2/3:

![lb-roundrobin](docs/hw2-04-lb-roundrobin.png)

#### 5. Failover при остановке backend'а

Останавливаем `backend-2` (`pct stop 722`), HAProxy через health-check выкидывает
его из ротации — запросы идут только на 1 и 3. После `pct start 722` backend
автоматически возвращается в пул:

![failover](docs/hw2-05-failover.png)

#### 6. Страница в браузере с картинкой

Открыто в браузере на Mac по адресу LB. Видно имя backend'а и встроенную
картинку, которая отдаётся через тот же LB (ACL `/picture.*` → storage):

![browser](docs/hw2-06-browser.png)

#### 7. Статистика HAProxy

Стандартная страница `/haproxy?stats` показывает все три backend'а в состоянии
`UP`, storage `UP`, результаты health-check (`L7OK/200`) и счётчики запросов:

![haproxy-stats](docs/hw2-07-haproxy-stats.png)

### Особенности реализации

- В LXC ни `apache2`, ни `haproxy` не стартуют через стандартный systemd unit
  из-за `status=226/NAMESPACE` — systemd внутри контейнера пытается создать
  mount namespace, что запрещено профилем AppArmor. Решено двумя путями:
  для Apache достаточно systemd-override с отключением security-опций
  (`PrivateTmp=no`, и т.п.), для HAProxy дополнительно потребовалось снять
  AppArmor-профиль самого контейнера через `lxc.apparmor.profile: unconfined`
  в `/etc/pve/lxc/724.conf`. Эта правка тоже автоматизирована через
  `null_resource`.
- В YC `user_data` cloud-init выполняется на старте ВМ. Здесь его роль играют
  `null_resource` с `remote-exec` через SSH на ноду Proxmox и команды `pct exec`
  внутрь контейнера. Это позволяет любой шаг настройки переиграть отдельно
  через `terraform taint`, не пересоздавая контейнер.
- HAProxy в "режиме L4" в задании — на практике HAProxy в HTTP-mode уже работает
  на L7. Для строгой L4-балансировки нужно было бы использовать `mode tcp`,
  но это исключило бы возможность маршрутизации по path и health-check по
  HTTP-статусу, что для ДЗ нежелательно.
