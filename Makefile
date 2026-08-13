INVENTORY ?= inventory/hosts.ini
PLAYBOOK ?= playbook.yml

.PHONY: help galaxy inventory secrets encrypt deploy ping syntax secrets-check

help:
	@echo "Cloud-1 — automated WordPress deploy (Ansible + Compose)"
	@echo
	@echo "  make galaxy         ansible-galaxy collection install -r requirements.yml"
	@echo "  make inventory      Copy inventory/hosts.example.ini -> inventory/hosts.ini"
	@echo "  make secrets        Generate group_vars/all/vault.yml with random passwords"
	@echo "  make encrypt        Encrypt vault.yml with ansible-vault"
	@echo "  make ping           Ansible ping against [cloud1]"
	@echo "  make deploy         ansible-playbook ... --ask-vault-pass"
	@echo "  make syntax         ansible-playbook --syntax-check"
	@echo "  make secrets-check  Fail if git-tracked files look like they contain secrets"

galaxy:
	ansible-galaxy collection install -r requirements.yml -p ./collections

inventory:
	cp -n inventory/hosts.example.ini inventory/hosts.ini
	@echo "Edit inventory/hosts.ini and replace both ansible_host values."

secrets:
	chmod +x scripts/init-secrets.sh
	./scripts/init-secrets.sh

encrypt:
	ansible-vault encrypt group_vars/all/vault.yml

deploy:
	ansible-playbook -i $(INVENTORY) $(PLAYBOOK) --ask-vault-pass

ping:
	ansible -i $(INVENTORY) cloud1 -m ping

syntax:
	ansible-playbook -i inventory/hosts.example.ini $(PLAYBOOK) --syntax-check

secrets-check:
	chmod +x scripts/secrets-check.sh scripts/eval-check.sh
	./scripts/secrets-check.sh
