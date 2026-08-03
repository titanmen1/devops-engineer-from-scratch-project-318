### Hexlet tests and linter status:
[![Actions Status](https://github.com/titanmen1/devops-engineer-from-scratch-project-318/actions/workflows/hexlet-check.yml/badge.svg)](https://github.com/titanmen1/devops-engineer-from-scratch-project-318/actions)

# Доска объявлений: наблюдаемость

Проект разворачивает приложение «доска объявлений» и стек наблюдаемости поверх него.
Инфраструктура состоит из двух виртуальных машин в Yandex Cloud:

| Роль | Хост | Адреса | Состав |
|---|---|---|---|
| `app` | `app1` | `158.160.188.73` / `10.130.0.29` | приложение, PostgreSQL, Nginx, Node Exporter, Nginx Exporter, Promtail |
| `monitoring` | `mon1` | `158.160.185.126` / `10.130.0.10` | Prometheus, Grafana, Loki |

Исходный код приложения: [titanmen1/project-devops-deploy](https://github.com/titanmen1/project-devops-deploy).
Образ собирается в CI и публикуется в GitHub Container Registry:
`ghcr.io/titanmen1/project-devops-deploy:latest`.

Pull request'ы в этот репозиторий не принимаются — это учебный проект.

## Инфраструктура

Сервер приложения — ВМ в Yandex Cloud, зона `ru-central1-d`, сеть `default`
(подсеть `10.130.0.0/24`), 2 vCPU × 20%, 2 ГБ RAM, диск HDD 20 ГБ, Ubuntu 24.04.
Хранилище картинок — бакет Object Storage `bulletins-318-media`.

| Что | Адрес | Доступ |
|---|---|---|
| Приложение (Nginx) | http://158.160.188.73 | из интернета |
| Приложение напрямую | http://158.160.188.73:8080 | из интернета |
| Health-check | http://10.130.0.29/actuator/health | подсеть `10.130.0.0/24` |
| Метрики приложения | http://10.130.0.29/actuator/prometheus | подсеть `10.130.0.0/24` |
| Метрики хоста | http://10.130.0.29/node-metrics | подсеть `10.130.0.0/24` |
| Метрики Nginx | http://10.130.0.29/nginx-metrics | подсеть `10.130.0.0/24` |
| Статистика Nginx (`stub_status`) | http://127.0.0.1/stub_status | только с самой машины |
| Бакет с картинками | https://storage.yandexcloud.net/bulletins-318-media | из интернета |
| Prometheus | http://158.160.185.126:9090 | из интернета |
| Prometheus: таргеты | http://158.160.185.126:9090/targets | из интернета |
| Prometheus: правила | http://158.160.185.126:9090/alerts | из интернета |
| Grafana | http://158.160.185.126:3000 | из интернета |
| Дашборд «Системные ресурсы» | http://158.160.185.126:3000/d/bulletins-system | из интернета |
| Дашборд «Состояние приложения» | http://158.160.185.126:3000/d/bulletins-app | из интернета |

### Порты

| Хост | Порт | Сервис | Откуда доступен | Чем ограничен |
|---|---|---|---|---|
| `app1` | 22 | SSH | из интернета | — |
| `app1` | 80 | Nginx | из интернета | — |
| `app1` | 8080 | приложение напрямую | из интернета | — |
| `app1` | 9090 | Actuator приложения | только `127.0.0.1` | публикация Docker на loopback |
| `app1` | 9100 | Node Exporter | только `127.0.0.1` | `--web.listen-address` |
| `app1` | 9113 | Nginx Exporter | только `127.0.0.1` | `--web.listen-address` |
| `app1` | 9080 | Promtail | только `127.0.0.1` | конфиг Promtail |
| `mon1` | 22 | SSH | из интернета | security group |
| `mon1` | 9090 | Prometheus | из интернета | security group |
| `mon1` | 3000 | Grafana | из интернета | security group |
| `mon1` | 3100 | Loki | только подсеть `10.130.0.0/24` | security group |

Метрики экспортеров наружу отдаёт Nginx по путям `/actuator/`, `/node-metrics`
и `/nginx-metrics`, разрешая доступ только с самой машины и из подсети
`10.130.0.0/24`. Публичный IP в Yandex Cloud транслируется one-to-one на
внутренний, поэтому привязка экспортера к внутреннему адресу защиты не даёт —
только loopback либо security group.

### Канал оповещений

Алерты Grafana уходят в контактную точку `ops-email` (email, адрес в vault).
SMTP-сервер в учебном проекте не подключён — подробности в разделе
[Алертинг](#алертинг).

## Структура репозитория

```text
.
├── ansible
│   ├── ansible.cfg                     # конфигурация Ansible
│   ├── .ansible-lint                   # правила линтера
│   ├── inventories/prod
│   │   ├── hosts.ini                   # группы app и monitoring
│   │   └── group_vars                  # переменные окружения prod
│   │       ├── all.yml
│   │       ├── app                     # настройки сервера приложения + vault
│   │       └── monitoring              # стек наблюдаемости + vault
│   ├── playbooks
│   │   ├── site.yml                    # основной плейбук: app + monitoring
│   │   └── smoke.yml                   # проверка живости стека
│   └── roles                           # common, postgres, node_exporter, app,
│                                       # nginx, nginx_exporter, promtail,
│                                       # prometheus, loki, grafana
├── assets                              # скриншоты дашбордов и алерта
├── Makefile                            # команды подготовки, деплоя и проверок
├── requirements.yml                    # роли и коллекции Ansible
└── README.md
```

## Требования к рабочей машине

- Ansible 2.15+
- Make
- SSH-ключ, добавленный на ВМ (`~/.ssh/ssh-key-yandex-cloud`)
- `ansible-lint` — для `make lint`

## Развёртывание с нуля

### 0. Подготовить инфраструктуру и ключи

Что нужно до запуска плейбуков:

1. SSH-ключ, которым Ansible будет ходить на серверы:

   ```bash
   ssh-keygen -t rsa -b 2048 -f ~/.ssh/ssh-key-yandex-cloud -C ubuntu
   ```

2. Две ВМ в Yandex Cloud в одной подсети (зона `ru-central1-d`): Ubuntu 24.04,
   2 vCPU × 20%, 2 ГБ RAM, диск HDD 20 ГБ, пользователь `ubuntu` и публичная
   часть ключа из шага 1. Одна машина — сервер приложения, вторая — наблюдаемость.
3. Бакет Object Storage и сервисный аккаунт с ролью `storage.editor`, у которого
   создан статический ключ доступа — приложение хранит там картинки объявлений.
4. Форк [репозитория приложения](https://github.com/hexlet-components/project-devops-deploy)
   с настроенным CI, публикующим образ в ghcr.io.

Сервер наблюдаемости, бакет и сервисный аккаунт в этом проекте создавались
OpenTofu; сама конфигурация в репозиторий не входит, так как задание её не требует.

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

[monitoring]
mon1 ansible_host=158.160.185.126 private_ip=10.130.0.10
```

Внутренний адрес используется для сбора метрик и отправки логов, публичный —
для SSH и внешних проверок.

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

Секреты сервера наблюдаемости лежат отдельно
(`ansible/inventories/prod/group_vars/monitoring/vault.example.yml`):

| Переменная | Назначение |
|---|---|
| `vault_grafana_admin_user` / `vault_grafana_admin_password` | администратор Grafana |
| `vault_alert_email` | получатель уведомлений об алертах |

Редактирование — `make vault-edit-monitoring`, просмотр — `make vault-view-monitoring`.

### 4. Проверить связь и развернуть

```bash
make ping      # проверка SSH-доступа к обоим серверам
make setup     # базовые пакеты, Docker, PostgreSQL
make deploy    # приложение, экспортеры, Prometheus, Grafana, Loki
```

Полный прогон одной командой — `make provision`. Плейбук идемпотентен: повторный
запуск на развёрнутом стенде даёт `changed=0`.

### 5. Убедиться, что всё работает

```bash
make smoke
```

Проверяет приложение, метрики, дашборды и доставку логов — подробности в разделе
[Проверки](#проверки).

## Команды

| Команда | Что делает |
|---|---|
| `make install` | ставит роли и коллекции Ansible |
| `make ping` | проверяет SSH-доступ к серверам |
| `make setup` | базовая подготовка: пакеты, Docker, PostgreSQL, экспортеры |
| `make deploy` | приложение, Nginx, Prometheus, Grafana, Loki |
| `make provision` | полный прогон плейбука |
| `make smoke` | проверка живости всего стека |
| `make lint` | `ansible-lint` по плейбукам и ролям |
| `make test` | `lint` + `smoke` |
| `make logs` | последние строки логов контейнера приложения |
| `make vault-*` | работа с секретами (`create`, `edit`, `view`) |
| `make vault-*-monitoring` | секреты сервера наблюдаемости |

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

## Prometheus

Развёрнут на `mon1` в контейнере, конфиг и данные лежат в отдельных каталогах
(`/opt/monitoring/prometheus/{config,data}`), срок хранения метрик — 15 дней.
Список таргетов задаётся в `ansible/inventories/prod/group_vars/monitoring/main.yml`
(`prometheus_scrape_targets`) и разворачивается в конфиг шаблоном, поэтому новый
экспортер добавляется одной записью в переменных.

Метрики забираются с сервера приложения через Nginx по внутреннему адресу — сами
порты экспортеров наружу закрыты:

| Job | Таргет | Путь |
|---|---|---|
| `prometheus` | `localhost:9090` | `/metrics` |
| `node` | `10.130.0.29:80` | `/node-metrics` |
| `bulletins-app` | `10.130.0.29:80` | `/actuator/prometheus` |
| `nginx` | `10.130.0.29:80` | `/nginx-metrics` |

Правила алертинга — `ansible/roles/prometheus/templates/alert_rules.yml.j2`,
пороги вынесены в переменные роли (`alert_cpu_threshold`, `alert_disk_threshold`
и другие). Группа `infrastructure` следит за доступностью таргетов, CPU, памятью,
диском и упавшими systemd-юнитами; группа `application` — за доступностью
приложения, долей 5xx, задержками, всплеском ERROR-логов и пулом соединений к БД.

Проверка, что все таргеты живы:

```bash
curl -s 'http://158.160.185.126:9090/api/v1/query?query=up' \
  | jq '.data.result[] | {job: .metric.job, up: .value[1]}'
```

Ожидаемый результат — `up = 1` у всех трёх job'ов, то же видно на странице
http://158.160.185.126:9090/targets. Плейбук выполняет эту проверку сам и падает,
если хотя бы один таргет не отвечает.

## Grafana

Развёрнута на `mon1` рядом с Prometheus, датасорсы и дашборды разворачиваются
через provisioning — интерфейс руками настраивать не нужно.

| Что | Значение |
|---|---|
| URL | http://158.160.185.126:3000 |
| Логин администратора | `admin` |
| Пароль | в vault, посмотреть — `make vault-view-monitoring` |
| Просмотр без логина | включён (роль `Viewer`), менять что-либо можно только под админом |

Датасорсы описаны в `ansible/roles/grafana/templates/datasources.yml.j2`:
`Prometheus` (`http://prometheus:9090`, обращение по имени контейнера в общей
docker-сети `monitoring`) и `Loki`, который включается переменной
`grafana_loki_enabled` на шаге с логами.

Дашборды лежат в репозитории как JSON:

| Дашборд | Файл | Содержание |
|---|---|---|
| [Системные ресурсы](http://158.160.185.126:3000/d/bulletins-system) | `ansible/roles/grafana/files/dashboards/system-resources.json` | аптайм, CPU по режимам, load average, память, диски, сеть, процессы, упавшие systemd-юниты |
| [Состояние приложения](http://158.160.185.126:3000/d/bulletins-app) | `ansible/roles/grafana/files/dashboards/application-overview.json` | доступность, RPS, коды ответов, эндпоинты, время ответа, память и потоки JVM, пул соединений к БД, логи по уровням |

Обновление дашбордов после правки JSON:

```bash
make deploy          # либо точечно: cd ansible && ansible-playbook playbooks/site.yml --tags grafana
```

Provisioning перечитывает файлы каждые 30 секунд, поэтому изменения появляются
без перезапуска контейнера.

![Системные ресурсы](assets/grafana-system-resources.png)

![Состояние приложения](assets/grafana-application-overview.png)

## Nginx

Reverse proxy отдаёт собственную статистику через `stub_status`, её читает
`nginx-prometheus-exporter` (роль `nginx_exporter`, контейнер в сети хоста).
Экспортер слушает `127.0.0.1:9113`, наружу метрики проксирует сам Nginx по
`/nginx-metrics` с фильтром по подсети мониторинга — порт экспортера закрыт.

| Метрика | Что показывает |
|---|---|
| `nginx_up` | доступен ли `stub_status` |
| `nginx_connections_active` | активные соединения |
| `nginx_connections_reading` / `_writing` / `_waiting` | соединения по фазам обработки |
| `nginx_connections_accepted` / `_handled` | принятые и обработанные соединения |
| `nginx_http_requests_total` | суммарное число HTTP-запросов |

`stub_status` открытого Nginx не отдаёт ни коды ответов, ни время обработки —
это возможности коммерческого Nginx Plus. Поэтому на дашборде
[Bulletins — Nginx](http://158.160.185.126:3000/d/bulletins-nginx) коды ответов и
задержка берутся из метрик приложения, а разбор по URL и времени ответа самого
прокси доступен через JSON access-лог в Loki.

Проверка:

```bash
# с сервера приложения — статистика Nginx
ssh ubuntu@158.160.188.73 'curl -s http://127.0.0.1/stub_status'
# Active connections: 4
# server accepts handled requests
#  190 190 688
# Reading: 0 Writing: 1 Waiting: 3

# метрики экспортера через Nginx (из подсети мониторинга)
ssh ubuntu@158.160.188.73 'curl -s http://10.130.0.29/nginx-metrics | grep ^nginx_'

# и в Prometheus
curl -s 'http://158.160.185.126:9090/api/v1/query?query=nginx_connections_active' | jq '.data.result[0].value[1]'
```

Конфигурация Prometheus проверяется `promtool` прямо в плейбуке —
`promtool check config` и `promtool check rules` выполняются внутри контейнера,
и деплой падает при ошибке.

![Nginx](assets/grafana-nginx.png)

## Логи

Логи собираются Promtail на сервере приложения и уходят в Loki на сервере
наблюдаемости. Оба конфига шаблонизированы Ansible.

| Компонент | Где | Как работает |
|---|---|---|
| Promtail | `app1`, контейнер в сети хоста | читает логи контейнеров через `docker_sd` и файлы Nginx, отправляет на `10.130.0.10:3100` |
| Loki | `mon1`, контейнер + volume `/opt/monitoring/loki/data` | хранит логи 7 дней, порт `3100` закрыт снаружи security group'ой |

Потоки и лейблы:

| Job | Источник | Лейблы |
|---|---|---|
| `containers` | stdout контейнеров (JSON-логи приложения) | `app`, `env`, `host`, `container`, `stream` |
| `nginx-access` | `/var/log/nginx/access.log` (JSON) | `app`, `env`, `host`, `status`, `request_method` |
| `nginx-error` | `/var/log/nginx/error.log` (текст) | `app`, `env`, `host` |

Код ответа и метод вынесены в лейблы, поэтому фильтровать запросы можно без
разбора JSON. Приложение **не пишет поле `level`** в JSON-логах (проверено на
потоке записей), поэтому фильтр по уровню логирования строится либо по тексту
сообщения, либо по метрике `logback_events_total{level="error"}` в Prometheus —
там уровни доступны.

### Готовые LogQL-запросы

Собраны на дашборде [Bulletins — логи](http://158.160.185.126:3000/d/bulletins-logs):

```logql
{job="containers", app="bulletins"}                          # все логи приложения
{job="containers", app="bulletins"} |= "Exception"           # поиск ошибок по тексту
{job="nginx-access", status=~"[45].."}                       # неуспешные запросы
{job="nginx-access"} | json | request_time > 1               # медленные запросы
{job="nginx-error"}                                          # ошибки Nginx
sum by (status) (rate({job="nginx-access"}[5m]))             # RPS по кодам ответа
sum(count_over_time({job="nginx-access", status=~"5.."}[5m])) # всплеск 5xx
```

На последнем запросе построен алерт «Всплеск 5xx в логах Nginx».

### Проверка доставки логов

Плейбук выполняет её сам: после старта Loki роль дожидается появления потоков
`containers` и `nginx-access`, иначе деплой падает. Вручную:

```bash
# какие потоки дошли до Loki
ssh ubuntu@158.160.185.126 'curl -s http://127.0.0.1:3100/loki/api/v1/label/job/values'
# {"status":"success","data":["containers","nginx-access","nginx-error"]}

# записать тестовую строку и найти её в Loki
ssh ubuntu@158.160.188.73 'logger -t bulletins-test "проверка доставки логов"'
curl -s -G 'http://158.160.185.126:3000/api/datasources/proxy/uid/loki/loki/api/v1/query_range' \
     --data-urlencode 'query={job="containers"} |= "проверка"'
```

Порт Loki снаружи закрыт — проверить можно так:

```bash
nc -z -w 5 158.160.185.126 3100 || echo "порт закрыт, как и задумано"
```

![Логи](assets/grafana-logs.png)

## Алертинг

Правила, контактная точка и политика маршрутизации разворачиваются provisioning'ом
из шаблонов роли `grafana` — в интерфейсе ничего настраивать не нужно:

| Файл | Что описывает |
|---|---|
| `ansible/roles/grafana/templates/alerting-rules.yml.j2` | правила (генерируются из списка `grafana_alert_rules`) |
| `ansible/roles/grafana/templates/alerting-contact-points.yml.j2` | контактная точка `ops-email` |
| `ansible/roles/grafana/templates/alerting-policies.yml.j2` | политика: `critical` уведомляет быстрее и повторяется чаще |

Сами правила описаны данными в `ansible/roles/grafana/defaults/main.yml`
(`grafana_alert_rules`), адрес получателя лежит в vault (`vault_alert_email`):

| Правило | Условие | Severity | `for` |
|---|---|---|---|
| Приложение недоступно | `up{job="bulletins-app"} < 1` | critical | 1m |
| Нет метрик от сервера приложения | `up{job="node"} < 1` | critical | 2m |
| Рост ошибок 5xx | доля 5xx > 5% | critical | 2m |
| Высокая загрузка CPU | > 85% | warning | 5m |
| Мало свободной памяти | < 15% | warning | 5m |
| Заканчивается место на диске | < 20% на `/` | critical | 5m |

Те же события продублированы правилами Prometheus
(`ansible/roles/prometheus/templates/alert_rules.yml.j2`) — они видны на странице
http://158.160.185.126:9090/alerts.

### Канал уведомлений

Контактная точка `ops-email` типа email создана и видна в
[Contact points](http://158.160.185.126:3000/alerting/notifications).
**SMTP-сервер в проекте намеренно не подключён** (`grafana_smtp_enabled: false`):
правила реально вычисляются и переходят в `Firing`, но письма не отправляются.
Чтобы включить реальную доставку, достаточно задать в
`ansible/inventories/prod/group_vars/monitoring/main.yml`:

```yaml
grafana_smtp_enabled: true
grafana_smtp_host: "smtp.example.com:587"
grafana_smtp_user: "{{ vault_smtp_user }}"
grafana_smtp_password: "{{ vault_smtp_password }}"
```

и выполнить `make deploy`.

### Где смотреть и как проверить

- список правил и их состояние — http://158.160.185.126:3000/alerting/list
- сработавшие уведомления — http://158.160.185.126:3000/alerting/groups

Триггернуть тестовый алерт можно, остановив приложение — через минуту правило
«Приложение недоступно» перейдёт в `Firing`:

```bash
cd ansible
ansible app -m shell -a "docker stop bulletins" --become     # ломаем
# ждём ~1 минуту, смотрим http://158.160.185.126:3000/alerting/list
ansible app -m shell -a "docker start bulletins" --become    # чиним
```

Проверка состояния правил через API:

```bash
curl -s -u admin:<пароль> \
  'http://158.160.185.126:3000/api/prometheus/grafana/api/v1/rules' \
  | jq '.data.groups[].rules[] | {name, state}'
```

Так выглядит сработавший алерт (приложение было остановлено на время проверки):

![Сработавший алерт](assets/grafana-alert-firing.png)

## Метрики

Собираются два источника: Node Exporter (состояние хоста) и Spring Actuator через
Micrometer (состояние приложения).

### Системные метрики (Node Exporter, `/node-metrics`)

| Категория | Метрики | Назначение |
|---|---|---|
| CPU | `node_load1`, `node_load5`, `node_load15`, `node_cpu_seconds_total` | загрузка и распределение времени CPU по режимам |
| Память | `node_memory_MemTotal_bytes`, `node_memory_MemAvailable_bytes`, `node_memory_SwapFree_bytes` | доступная память, признак нехватки RAM |
| Диски | `node_filesystem_size_bytes`, `node_filesystem_avail_bytes`, `node_disk_io_time_seconds_total` | свободное место и нагрузка на диск |
| Сеть | `node_network_receive_bytes_total`, `node_network_transmit_bytes_total`, `node_network_up` | трафик и состояние интерфейсов |
| Процессы | `node_procs_running`, `node_procs_blocked`, `node_forks_total` | очередь выполнения, заблокированные процессы |
| Системные сервисы | `node_systemd_unit_state`, `node_systemd_units` | состояние юнитов systemd (`active`/`failed`) |
| Время работы | `node_boot_time_seconds`, `node_time_seconds` | аптайм и расхождение часов |

### Метрики приложения (Actuator, `/actuator/prometheus`)

| Категория | Метрики | Назначение |
|---|---|---|
| HTTP | `http_server_requests_seconds_count`, `http_server_requests_seconds_sum`, `http_server_requests_seconds_max` | RPS, задержки и коды ответов по эндпоинтам |
| JVM: память | `jvm_memory_used_bytes`, `jvm_memory_max_bytes`, `jvm_memory_usage_after_gc` | утечки и давление на heap |
| JVM: сборка мусора | `jvm_gc_pause_seconds_count`, `jvm_gc_pause_seconds_sum`, `jvm_gc_memory_promoted_bytes` | паузы GC |
| JVM: потоки | `jvm_threads_live_threads`, `jvm_threads_peak_threads`, `jvm_threads_states_threads` | утечки потоков |
| Пул БД | `hikaricp_connections_active`, `hikaricp_connections_idle`, `hikaricp_connections_pending`, `hikaricp_connections_timeout_total` | исчерпание пула соединений к PostgreSQL |
| Процесс | `process_uptime_seconds`, `process_cpu_usage`, `process_files_open_files` | аптайм, потребление CPU, файловые дескрипторы |
| Система | `system_cpu_usage`, `system_cpu_count`, `system_load_average_1m` | нагрузка глазами JVM |
| Логи | `logback_events_total` | количество записей по уровням, основа алерта на всплеск `ERROR` |
| Tomcat | `tomcat_sessions_active_current_sessions`, `tomcat_sessions_rejected_sessions_total` | активные сессии |

Все метрики приложения помечены тегами `application="bulletins"` и
`environment="prod"` — по ним удобно фильтровать в Prometheus и Grafana.

### Логи Nginx

Access-лог пишется в JSON (`log_format json_combined`) в `/var/log/nginx/access.log`
и содержит `@timestamp`, `status`, `request_time`, `upstream_response_time`,
`upstream_addr` — на шаге 7 его заберёт Promtail без дополнительного парсинга.
Error-лог остаётся в текстовом формате: JSON для него Nginx не поддерживает.

## Проверки

### Автоматические

```bash
make lint     # ansible-lint, профиль production
make smoke    # живость всего стека
make test     # то и другое
```

`make lint` проверяет плейбуки и роли по профилю `production`; роли из
ansible-galaxy исключены в `ansible/.ansible-lint`, поскольку это чужой код.

`make smoke` (`ansible/playbooks/smoke.yml`) ничего не меняет на серверах и
проверяет шестнадцать вещей:

| Сервер | Что проверяется |
|---|---|
| `app1` | приложение через Nginx, `/api/bulletins`, health в состоянии `UP` |
| `app1` | отдаются метрики приложения, хоста и Nginx |
| `app1` | `/actuator/` снаружи отвечает `403` |
| `app1` | запущены контейнеры `bulletins`, `bulletins-postgres`, `node-exporter`, `nginx-exporter`, `promtail` |
| `mon1` | Prometheus готов, **все** таргеты `up == 1` |
| `mon1` | Grafana отвечает, дашбордов не меньше четырёх |
| `mon1` | Loki готов, логи с сервера приложения доходят |
| `mon1` | порт Loki закрыт снаружи |

Кроме того, проверки встроены в сам деплой: плейбук дожидается `200` от
`/actuator/health`, от `/metrics` Node Exporter и Nginx Exporter, прогоняет
`promtool check config` и `promtool check rules`, убеждается, что все таргеты
Prometheus отвечают, а Loki принимает логи. Любая неудача роняет `make deploy`.

### Ручные

Снаружи доступны только приложение и статика:

```bash
curl -I http://158.160.188.73/                  # статика через Nginx, 200
curl http://158.160.188.73/api/bulletins        # API приложения, 200
curl -o /dev/null -w '%{http_code}\n' \
     http://158.160.188.73/actuator/health      # 403 — метрики закрыты снаружи
make logs                                       # логи контейнера приложения
```

Метрики проверяются с самой машины или из подсети мониторинга:

```bash
ssh ubuntu@158.160.188.73

curl -s http://10.130.0.29/actuator/health                       # {"status":"UP"}
curl -s http://10.130.0.29/actuator/prometheus | head            # метрики приложения
curl -s http://10.130.0.29/node-metrics | grep '^node_load1'     # метрики хоста
curl -s http://10.130.0.29/node-metrics | grep -c '^node_systemd_unit_state'
tail -1 /var/log/nginx/access.log                                # JSON access-лог
```

Те же проверки одной командой с рабочей машины:

```bash
cd ansible
ansible app -m shell -a "curl -s http://10.130.0.29/actuator/prometheus | head" --become
```

Проверка мониторинга и логов:

```bash
# все таргеты живы
curl -s 'http://158.160.185.126:9090/api/v1/query?query=up' \
  | jq '.data.result[] | {job: .metric.job, up: .value[1]}'

# дашборды на месте
curl -s 'http://158.160.185.126:3000/api/search?type=dash-db' | jq '.[].title'

# логи доходят до Loki
ssh ubuntu@158.160.185.126 'curl -s http://127.0.0.1:3100/loki/api/v1/label/job/values'
```

Триггернуть алерт вручную можно остановкой приложения — процедура описана в
разделе [Алертинг](#алертинг).

## Скриншоты

| Что | Файл |
|---|---|
| Системные ресурсы | [assets/grafana-system-resources.png](assets/grafana-system-resources.png) |
| Состояние приложения | [assets/grafana-application-overview.png](assets/grafana-application-overview.png) |
| Nginx | [assets/grafana-nginx.png](assets/grafana-nginx.png) |
| Логи | [assets/grafana-logs.png](assets/grafana-logs.png) |
| Сработавший алерт | [assets/grafana-alert-firing.png](assets/grafana-alert-firing.png) |
