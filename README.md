### Hexlet tests and linter status:
[![Actions Status](https://github.com/titanmen1/devops-engineer-from-scratch-project-318/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/titanmen1/devops-engineer-from-scratch-project-318/actions)

# Доска объявлений: наблюдаемость

Проект разворачивает приложение «доска объявлений» и стек наблюдаемости поверх него.
Инфраструктура состоит из двух виртуальных машин в Yandex Cloud:

| Роль | Хост | Состав |
|---|---|---|
| `app` | `app1` | приложение в Docker, PostgreSQL, Nginx, экспортеры |
| `monitoring` | `mon1` | Prometheus, Grafana, Loki *(появится на шаге 3)* |

Исходный код приложения: [titanmen1/project-devops-deploy](https://github.com/titanmen1/project-devops-deploy).
Образ собирается в CI и публикуется в GitHub Container Registry:
`ghcr.io/titanmen1/project-devops-deploy:latest`.

Pull request'ы в этот репозиторий не принимаются — это учебный проект.

## Инфраструктура

Сервер приложения — ВМ в Yandex Cloud, зона `ru-central1-d`, сеть `default`
(подсеть `10.130.0.0/24`), 2 vCPU × 20%, 2 ГБ RAM, диск HDD 20 ГБ, Ubuntu 24.04.
Хранилище картинок — бакет Object Storage `bulletins-318-media`.

| Что | Адрес |
|---|---|
| Приложение (Nginx) | http://158.160.188.73 |
| Приложение напрямую | http://158.160.188.73:8080 |
| Health-check | http://158.160.188.73:9090/actuator/health |
| Метрики приложения | http://158.160.188.73:9090/actuator/prometheus |
| Бакет с картинками | https://storage.yandexcloud.net/bulletins-318-media |

## Структура репозитория

```text
.
├── ansible
│   ├── ansible.cfg                     # конфигурация Ansible
│   ├── inventories/prod
│   │   ├── hosts.ini                   # группы app и monitoring
│   │   └── group_vars                  # переменные окружения prod
│   │       ├── all.yml
│   │       └── app                     # настройки сервера приложения + vault
│   ├── playbooks/site.yml              # основной плейбук
│   └── roles                           # common, postgres, app, nginx
├── Makefile                            # команды подготовки и деплоя
├── requirements.yml                    # роли и коллекции Ansible
└── README.md
```

## Требования к рабочей машине

- Ansible 2.15+
- Make
- SSH-ключ, добавленный на ВМ (`~/.ssh/ssh-key-yandex-cloud`)

## Развёртывание

### 1. Установить зависимости

```bash
make install
```

Ставит роль `geerlingguy.docker` и коллекции `community.docker`, `community.general`.

### 2. Прописать адреса серверов

В `ansible/inventories/prod/hosts.ini` указываются публичный и внутренний IP ВМ:

```ini
[app]
app1 ansible_host=158.160.188.73 private_ip=10.130.0.29
```

### 3. Создать файл с секретами

Пароль от vault лежит в `.vault_pass` в корне репозитория (в git не попадает,
путь к нему прописан в `ansible/ansible.cfg`):

```bash
echo "<пароль-от-vault>" > .vault_pass
make vault-create
```

Набор переменных — в `ansible/inventories/prod/group_vars/app/vault.example.yml`:

| Переменная | Назначение |
|---|---|
| `vault_postgres_user` / `vault_postgres_password` | учётные данные PostgreSQL |
| `vault_storage_s3_bucket` | имя бакета Object Storage |
| `vault_storage_s3_region` | регион, `ru-central1` |
| `vault_storage_s3_endpoint` | `https://storage.yandexcloud.net` |
| `vault_storage_s3_accesskey` / `vault_storage_s3_secretkey` | ключи сервисного аккаунта |
| `vault_storage_s3_cdnurl` | базовый URL для чтения объектов |

Редактирование — `make vault-edit`, просмотр — `make vault-view`.

### 4. Проверить связь и развернуть

```bash
make ping      # проверка SSH-доступа
make setup     # базовые пакеты, Docker, PostgreSQL
make deploy    # приложение и Nginx
```

Полный прогон одной командой — `make provision`.

## Переменные окружения приложения

Передаются в контейнер плейбуком
(`ansible/inventories/prod/group_vars/app/main.yml`):

| Переменная | Значение |
|---|---|
| `SPRING_PROFILES_ACTIVE` | `prod` |
| `SPRING_DATASOURCE_URL` | `jdbc:postgresql://bulletins-postgres:5432/bulletins` |
| `SPRING_DATASOURCE_USERNAME` / `SPRING_DATASOURCE_PASSWORD` | из vault |
| `STORAGE_S3_*` | параметры Object Storage из vault |
| `JDK_JAVA_OPTIONS` | `-Xmx512m` — ВМ минимальной конфигурации |

## Проверка результата

```bash
curl -I http://158.160.188.73/                            # статика через Nginx
curl http://158.160.188.73:9090/actuator/health           # {"status":"UP"}
curl http://158.160.188.73:8080/api/bulletins             # API приложения
make logs                                                 # логи контейнера
```

Плейбук сам дожидается ответа `200` от `/actuator/health`, поэтому неуспешный
запуск приложения приводит к падению `make deploy`.
