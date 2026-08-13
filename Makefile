INVENTORY ?= inventory/hosts.ini
PLAYBOOK ?= site.yml

.PHONY: help inventory secrets encrypt deploy deploy-plain ping syntax

help:
	@echo "Cloud-1 — automated WordPress deploy (Ansible + Compose)"
	@echo
	@echo "  make inventory     Copy inventory/hosts.example.ini -> inventory/hosts.ini"
	@echo "  make secrets       Generate group_vars/all/vault.yml with random passwords"
	@echo "  make encrypt       Encrypt vault.yml with ansible-vault (optional)"
	@echo "  make ping          Ansible ping against [cloud1]"
	@echo "  make deploy        Run the playbook (--ask-vault-pass)"
	@echo "  make deploy-plain  Run the playbook (unencrypted vault.yml)"
	@echo "  make syntax        ansible-playbook --syntax-check"

inventory:
	cp -n inventory/hosts.example.ini inventory/hosts.ini
	@echo "Edit inventory/hosts.ini and set ansible_host to your Ubuntu VM IPv4."

secrets:
	chmod +x scripts/init-secrets.sh
	./scripts/init-secrets.sh

encrypt:
	ansible-vault encrypt group_vars/all/vault.yml

deploy:
	ansible-playbook -i $(INVENTORY) $(PLAYBOOK) --ask-vault-pass

deploy-plain:
	ansible-playbook -i $(INVENTORY) $(PLAYBOOK)

ping:
	ansible -i $(INVENTORY) cloud1 -m ping

syntax:
	ansible-playbook -i inventory/hosts.example.ini $(PLAYBOOK) --syntax-check
