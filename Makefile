# Run "make" for the list of commands.

VMS ?= 1
N ?= 2
BIN := .venv/bin/
# direnv activates the devenv venv, which already has the pinned Ansible.
ifneq ($(VIRTUAL_ENV),)
ifneq ($(wildcard $(VIRTUAL_ENV)/bin/ansible),)
BIN := $(VIRTUAL_ENV)/bin/
endif
endif
INV := inventory/hosts.ini
CONFIG_DIR := $(or $(CLOUD1_CONFIG),$(HOME)/.config/cloud-1)

# .env and $(INV) are links to the private folder above (see scripts/link-config.sh), so a
# wiped /goinfre or a fresh clone never loses them. Link before anything reads the inventory.
ifeq ($(wildcard $(INV)),)
$(shell ./scripts/link-config.sh >/dev/null 2>&1)
endif

HOST := $(shell sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' $(INV) 2>/dev/null | head -1)
SSHUSER := $(or $(shell sed -n 's/.*ansible_user=\([^ ]*\).*/\1/p' $(INV) 2>/dev/null | head -1),root)
KEYFILE := $(shell sed -n 's/.*ansible_ssh_private_key_file=\([^ ]*\).*/\1/p' $(INV) 2>/dev/null | head -1)
SSH := ssh -o StrictHostKeyChecking=accept-new $(if $(KEYFILE),-i $(KEYFILE) -o IdentitiesOnly=yes,) $(SSHUSER)@$(HOST)
SCP := scp -q -o StrictHostKeyChecking=accept-new $(if $(KEYFILE),-i $(KEYFILE) -o IdentitiesOnly=yes,)

.PHONY: help setup link env deploy creds check demo backup restore compose local down

help:
	@echo 'Cloud-1: WordPress behind a load balancer, deployed with Ansible'
	@echo
	@echo '  make env          write .env with readable random logins and passwords'
	@echo '  make deploy       install everything, then show the logins (N=4 for 4 web nodes)'
	@echo '  make creds        show the logins again (FORMAT=json for JSON)'
	@echo '  make check        run the checks on the server'
	@echo '  make demo         evaluator demo: balancing, session, upload, ports'
	@echo '  make backup       copy a database dump to $(CONFIG_DIR)/backups'
	@echo '  make restore FILE=<a dump made by make backup>'
	@echo '  make local        test in a local VM (VMS=2 for two); make down deletes it'
	@echo
	@echo 'First time:  make env && edit $(INV) && make deploy'

setup: collections/.installed link

link:
	@./scripts/link-config.sh

env: link
	./scripts/gen-env.sh $(if $(FORCE),--force)

define need_real_host
	@! grep -qE '^[^#]*ansible_host=192\.0\.2\.' $(INV) || \
	  { echo 'Put your server IP in $(INV) first (it still has the 192.0.2.x placeholders).'; \
	    echo 'To test on this machine instead, run: make local'; exit 1; }
endef

deploy: setup
	$(need_real_host)
	$(BIN)ansible-playbook -i $(INV) playbook.yml -e '{"cloud1_web_nodes": $(N)}'
	@./scripts/show-creds.sh

creds:
	@./scripts/show-creds.sh $(if $(filter json,$(FORMAT)),--json)

check: setup
	$(need_real_host)
	$(BIN)ansible cloud1 -i $(INV) -b -m script -a scripts/eval-check.sh

demo: setup
	$(need_real_host)
	./scripts/demo.sh

backup: setup
	$(need_real_host)
	@mkdir -p $(CONFIG_DIR)/backups
	@f=$$($(SSH) /usr/local/sbin/cloud1-backup) && $(SCP) $(SSHUSER)@$(HOST):$$f $(CONFIG_DIR)/backups/ && echo "saved $(CONFIG_DIR)/backups/$$(basename $$f)"

restore: setup
	$(need_real_host)
	@test -n '$(FILE)' || { echo 'usage: make restore FILE=<a dump from make backup>'; exit 1; }
	@remote=$$($(SSH) 'install -d -m 700 /srv/cloud-1/backups && mktemp --suffix=.sql.gz /srv/cloud-1/backups/restore-XXXXXX'); \
	  $(SCP) '$(FILE)' $(SSHUSER)@$(HOST):"$$remote"; \
	  $(SSH) "/usr/local/sbin/cloud1-restore '$$remote' && rm -f '$$remote'"

# Developers only: rewrite docker-compose.yml (repo root) from the Ansible template.
compose:
	python3 scripts/render-compose.py

local: setup
	./scripts/local-vm.sh up $(VMS)

down:
	./scripts/local-vm.sh down

# Ubuntu 20.04 ships Python 3.8. ansible-core 2.20 refuses to manage it
# (2.19 still accepts 3.8). Stay on 2.16–2.18.
$(BIN)ansible:
	python3 -m venv .venv
	$(BIN)pip install 'ansible-core>=2.16,<2.19'

collections/.installed: requirements.yml | $(BIN)ansible
	$(BIN)ansible-galaxy collection install -r requirements.yml -p ./collections
	@touch $@
