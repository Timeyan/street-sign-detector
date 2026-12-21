# Отчёт по развёртыванию Street Sign Detector в OpenStack

**Дисциплина:** Современные технологии облачных вычислений  
**Преподаватель:** Лукашин А. А.  
**Участники проекта:**
- Бадашкеев Андрей – ML-разработчик
- Емельянов Александр – backend-разработчик
- Макарова Полина – frontend-разработчик
- Копац Алексей – DevOps

**Дата:** 21.12.2026

## 1. Цель работы

Развернуть готовое приложение Street Sign Detector на новой виртуальной машине
в OpenStack. Инфраструктуру создаёт Terraform, настройку ВМ и запуск приложения
выполняет Ansible. Результат – работающий стенд, доступный из сети
`192.168.24.0/24` и управляемый удалённо.

## 2. Кратко о приложении

Street Sign Detector – веб-приложение для распознавания дорожных знаков на
изображениях. Пользователь загружает изображение на странице, backend ставит
задачу в очередь, CPU-воркер запускает YOLO-модель и возвращает список знаков с
координатами и уверенностью.

Основные компоненты:

- **frontend** – веб-страница и nginx;
- **api** – FastAPI, приём изображений и выдача результатов;
- **kafka** – очередь задач;
- **worker** – CPU-воркеры с YOLO-моделью;
- **redis** – статусы и результаты задач;
- **prometheus** и **grafana** – метрики и их визуализация.

Модель использует реальные веса `ml/models/model_weights.pt` (~22 МБ). На стенде
запущены два CPU-воркера и две партиции Kafka.

Поток обработки:

`frontend → POST /detect → api → Kafka → worker → Redis → GET /result/{task_id}`

## 3. Задание и результат

| Требование | Результат |
|---|---|
| Новая ВМ в OpenStack | Создана ВМ `street-sign-detector-vm` средствами Terraform |
| 4 vCPU / 8 ГБ RAM | Flavor `m1.large` |
| Настройка и запуск через Ansible | Playbook `deploy/ansible/site.yml` |
| Доступ из `192.168.24.0/24` | Security Group и UFW: порты `22`, `80`, `8000`, `3000`, `9090` |
| CPU-воркер без GPU | Образ `Dockerfile.worker`, compose `docker-compose.deploy.yml` |
| Реальные веса модели | `ml/models/model_weights.pt`, около 22 МБ |
| Удалённое управление | `deploy/deploy.sh`, SSH, SSH-туннель |
| Проверка работоспособности | Ansible smoke-тест и `deploy/verify.sh` |

## 4. Конфигурация стенда

| Параметр | Значение |
|---|---|
| ВМ | `street-sign-detector-vm` |
| ID инстанса | `ecdee780-0886-48c9-9c03-4eaa56bcfabe` |
| Flavor | `m1.large` (4 vCPU / 8 ГБ RAM) |
| ОС | Ubuntu 24.04.4 LTS, kernel `6.8.0-106-generic` |
| Root-том | 30 ГБ |
| Сеть | `student-net`, фиксированный IP `192.168.24.145` |
| Security Group | `street-sign-detector-sg` |
| Контейнеры | `api`, `frontend`, `kafka`, `redis`, `worker-1`, `worker-2`, `prometheus`, `grafana` |
| Инструменты | Terraform 1.9.8, Ansible 15.1.0, Docker 29.10.2, Docker Compose v5.8.1 |

Схема взаимодействия компонентов:

```
frontend :80 → api :8000 → kafka :9092 → worker-1 / worker-2 → redis :6379
prometheus :9090 → api:8000, worker:8001
grafana :3000 → prometheus:9090
```

Снаружи доступны frontend, API, Grafana и Prometheus. Kafka и Redis
опубликованы только на `127.0.0.1` ВМ.

Floating IP не выделялся: в проекте исчерпана квота на floating IP, поэтому
используется фиксированный адрес `192.168.24.145`, доступный через VPN.
Параметр `assign_floating_ip` в Terraform позволяет включить floating IP, если
квота появится.

## 5. Terraform: инфраструктура

### 5.1. Файлы

```
deploy/terraform/
├── versions.tf          # провайдер openstack ~> 3.6.0
├── variables.tf         # образ, flavor, сеть, CIDR, порты, том, ключ
├── main.tf              # SG, порт, том, ВМ, опциональный floating IP
├── outputs.tf           # IP, URL, SSH/tunnel-команды, inventory
├── terraform.tfvars     # фактические значения стенда
└── terraform.tfstate    # состояние
```

### 5.2. Созданные ресурсы

- `openstack_networking_secgroup_v2.app` – security group
  `street-sign-detector-sg`;
- `openstack_networking_secgroup_rule_v2.ssh` – TCP/22 с `192.168.24.0/24`;
- `openstack_networking_secgroup_rule_v2.web[...]` – TCP/80, 8000, 3000, 9090
  с `192.168.24.0/24`;
- `openstack_networking_port_v2.app` – порт в `student-net` с фиксированным IP;
- `openstack_blockstorage_volume_v3.root` – root-том 30 ГБ из `ubuntu-24.04`;
- `openstack_compute_instance_v2.app` – ВМ `street-sign-detector-vm`;
- `openstack_networking_floatingip_v2.app` – не создаётся, так как
  `assign_floating_ip = false`.

### 5.3. Основные параметры

```hcl
image_name         = "ubuntu-24.04"
flavor_name        = "m1.large"
root_volume_size   = 30
network_name       = "student-net"
keypair_name       = "kopats-key"
allowed_cidr       = "192.168.24.0/24"
ssh_cidr           = "192.168.24.0/24"
assign_floating_ip = false
```

Провайдер OpenStack зафиксирован в `versions.tf` (версия 3.6.0), состояние
хранится в `deploy/terraform/terraform.tfstate`.

### 5.4. Выходы Terraform

| Output | Значение |
|---|---|
| `access_host` | `192.168.24.145` |
| `fixed_ip` | `192.168.24.145` |
| `http_url` | `http://192.168.24.145` |
| `api_url` | `http://192.168.24.145:8000` |
| `grafana_url` | `http://192.168.24.145:3000` |
| `prometheus_url` | `http://192.168.24.145:9090` |
| `instance_id` | `ecdee780-0886-48c9-9c03-4eaa56bcfabe` |
| `ssh_command` | `ssh -i ~/.ssh/kopats-key ubuntu@192.168.24.145` |
| `ssh_tunnel_command` | команда с пробросом портов `18080`, `18000`, `13000`, `19090` |
| `ansible_inventory` | строка для `deploy/ansible/inventory.ini` |

`deploy/deploy.sh` использует файл доступа к OpenStack, формирует
`deploy/ansible/inventory.ini` из выхода `ansible_inventory` и запускает
Ansible.

## 6. Ansible: настройка и запуск

Playbook `deploy/ansible/site.yml` последовательно применяет роли:

1. **common** – базовые пакеты, настройка UFW;
2. **docker** – установка Docker Engine и плагина Docker Compose, добавление
   пользователя `ubuntu` в группу `docker`;
3. **app** – подготовка и запуск приложения.

Роль `app` выполняет следующие шаги:

- собирает архив проекта и загружает его в `/opt/street-sign-detector`;
- формирует файл `.env` из шаблона: порты, число воркеров, параметры Grafana;
- собирает образы `street-sign-api:latest`, `street-sign-worker:cpu` и
  `street-sign-frontend:latest`;
- поднимает стек командой
  `docker compose -f docker-compose.deploy.yml --env-file .env up -d --remove-orphans --scale worker=2`;
- перезапускает frontend, чтобы nginx обновил адрес API после пересоздания
  контейнера;
- ждёт доступности `/health` через frontend и регистрации воркеров в Redis;
- отправляет `tests/test_data/test_image.jpg` в `POST /detect`, дожидается
  статуса `completed` и проверяет число найденных объектов.

Повторный запуск Ansible пересобирает образы и перезапускает стек, не
пересоздавая виртуальную машину.

### Команды управления

| Команда | Назначение |
|---|---|
| `./deploy/deploy.sh deploy` | Создать инфраструктуру и развернуть приложение |
| `./deploy/deploy.sh plan` | Показать план Terraform |
| `./deploy/deploy.sh apply` | Применить только Terraform |
| `./deploy/deploy.sh configure` | Передеплоить приложение через Ansible |
| `./deploy/deploy.sh status` | Показать контейнеры и health |
| `./deploy/deploy.sh logs worker` | Показать логи сервиса |
| `./deploy/deploy.sh ssh` | Подключиться к ВМ по SSH |
| `./deploy/deploy.sh tunnel` | Поднять SSH-туннель |
| `./deploy/deploy.sh destroy` | Удалить ВМ и созданные ресурсы |
| `./deploy/verify.sh` | Выполнить сквозную проверку стенда |

## 7. Ход развёртывания

1. Проверен доступ к OpenStack: VPN до `192.168.24.0/24`, SSH-ключ и
   application credential.
2. Выполнен `terraform apply`: созданы security group, порт, root-том и ВМ.
   Получен фиксированный IP `192.168.24.145`.
3. Из выходов Terraform сформирован inventory для Ansible.
4. Запущен playbook Ansible: установлен Docker, настроен UFW, скопирован проект,
   собраны образы и запущены контейнеры.
5. Ansible smoke-тест отправил тестовое изображение и подтвердил, что задача
   прошла через Kafka и воркер и завершилась со статусом `completed`.
6. Выполнена сквозная проверка `./deploy/verify.sh`.

## 8. Проверка работоспособности

Проверка объединяет HTTP-эндпоинты, состояние Prometheus и полный цикл
детекции. Команда `./deploy/verify.sh` выполняет 10 проверок; результат –
10 успешно, 0 ошибок.

| Проверка | Результат |
|---|---|
| Frontend, `/health` через nginx, API, Swagger, Grafana, Prometheus | HTTP 200 |
| Таргеты Prometheus | `api` и `worker-cpu` в состоянии `up` |
| Сквозная детекция `POST /detect → worker → GET /result/{task_id}` | `completed`, найдено 2 знака |
| Два параллельных запроса | оба `completed`, по 2 знака |
| Повторный `terraform plan` | `No changes` |
| Контейнеры | все 8 запущены; `api`, `kafka`, `redis`, `worker-1`, `worker-2` – `healthy` |

Скриншоты проверки находятся в `deploy/screenshots/`.

## 9. Доступ и управление

| Сервис | Адрес |
|---|---|
| Frontend | http://192.168.24.145 |
| Swagger API | http://192.168.24.145:8000/docs |
| Grafana | http://192.168.24.145:3000 (`admin` / `admin`) |
| Prometheus | http://192.168.24.145:9090 |

SSH:

```bash
ssh -i ~/.ssh/kopats-key ubuntu@192.168.24.145
# или
./deploy/deploy.sh ssh
```

SSH-туннель как резервный способ доступа:

```bash
./deploy/deploy.sh tunnel
# Frontend:   http://localhost:18080
# Swagger:    http://localhost:18000/docs
# Grafana:    http://localhost:13000
# Prometheus: http://localhost:19090
```

На ВМ проект расположен в `/opt/street-sign-detector`. Управление контейнерами
выполняется через `docker compose -f docker-compose.deploy.yml --env-file .env`;
команды `./deploy/deploy.sh status`, `logs` и `configure` обращаются к ВМ по
SSH.

## 10. Заключение

Задача развёртывания выполнена. Terraform создал изолированную инфраструктуру
в OpenStack: ВМ `street-sign-detector-vm`, root-том, сетевой порт и security
group. Ansible настроил операционную систему, установил Docker, подготовил
окружение и запустил приложение. Приложение работает, проверено сквозной
детекцией и параллельной обработкой запросов; стенд доступен по адресу
`192.168.24.145` через VPN, предусмотрен SSH-туннель. Инфраструктура описана
кодом и воспроизводится командами `./deploy/deploy.sh deploy` и
`./deploy/deploy.sh configure`.
