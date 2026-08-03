ANSIBLE_DIR := ansible
PLAYBOOK := playbooks/site.yml
SMOKE_PLAYBOOK := playbooks/smoke.yml
VAULT_FILE := inventories/prod/group_vars/app/vault.yml
VAULT_FILE_MON := inventories/prod/group_vars/monitoring/vault.yml

.PHONY: install ping setup deploy provision logs vault-create vault-edit vault-view \
	vault-edit-monitoring vault-view-monitoring lint smoke test

# Установка зависимостей Ansible (роли и коллекции).
install:
	ansible-galaxy role install -r requirements.yml -p $(ANSIBLE_DIR)/roles
	ansible-galaxy collection install -r requirements.yml

# Проверка связи с серверами из инвентаря.
ping:
	cd $(ANSIBLE_DIR) && ansible all -m ping

# Подготовка сервера: базовые пакеты, Docker, PostgreSQL.
setup:
	cd $(ANSIBLE_DIR) && ansible-playbook $(PLAYBOOK) --tags setup
# Деплой приложения и настройка Nginx.
deploy:
	cd $(ANSIBLE_DIR) && ansible-playbook $(PLAYBOOK) --tags deploy
# Полный прогон плейбука.
provision:
	cd $(ANSIBLE_DIR) && ansible-playbook $(PLAYBOOK)
# Логи контейнера приложения.
logs:
	cd $(ANSIBLE_DIR) && ansible app -a "docker logs --tail 100 bulletins" --become

# Секреты сервера приложения: доступы к БД и Object Storage.
vault-create:
	cd $(ANSIBLE_DIR) && ansible-vault create $(VAULT_FILE)

vault-edit:
	cd $(ANSIBLE_DIR) && ansible-vault edit $(VAULT_FILE)

vault-view:
	cd $(ANSIBLE_DIR) && ansible-vault view $(VAULT_FILE)

# Секреты сервера наблюдаемости: админ Grafana, токены уведомлений.
vault-edit-monitoring:
	cd $(ANSIBLE_DIR) && ansible-vault edit $(VAULT_FILE_MON)

vault-view-monitoring:
	cd $(ANSIBLE_DIR) && ansible-vault view $(VAULT_FILE_MON)

# Статический анализ плейбуков и ролей.
lint:
	cd $(ANSIBLE_DIR) && ansible-lint playbooks roles

# Проверка живости всего стека: приложение, метрики, дашборды, логи.
smoke:
	cd $(ANSIBLE_DIR) && ansible-playbook $(SMOKE_PLAYBOOK)

# Полная проверка перед сдачей: линтер плюс smoke-тесты.
test: lint smoke
