# make           local test: create an Ubuntu 20.04 VM, deploy, check (VMS=2 for two)
# make down      delete the local test VM(s)
# make setup     install Ansible, create .env and inventory/hosts.ini (existing files are kept)
# make deploy    deploy to the servers in inventory/hosts.ini
# "make" and "make deploy" run the setup themselves.

VMS ?= 1
BIN := .venv/bin/

.PHONY: local down setup deploy

local: setup
	./scripts/local-vm.sh up $(VMS)

down:
	./scripts/local-vm.sh down

setup: collections/.installed .env inventory/hosts.ini

# No prerequisites on purpose: these are copied only when missing.
.env:
	cp .env.example .env

inventory/hosts.ini:
	cp inventory/hosts.example.ini inventory/hosts.ini

deploy: setup
	@! grep -qE '^[^#]*ansible_host=192\.0\.2\.' inventory/hosts.ini || \
	  { echo 'make deploy is for a cloud server: put its IP in inventory/hosts.ini and strong passwords in .env.'; \
	    echo 'For the local test VM, run: make'; exit 1; }
	$(BIN)ansible-playbook -i inventory/hosts.ini playbook.yml

# ansible-core 2.20 rejects Python 3.8, which Ubuntu 20.04 ships.
$(BIN)ansible:
	python3 -m venv .venv
	$(BIN)pip install 'ansible-core>=2.16,<2.19'

collections/.installed: requirements.yml | $(BIN)ansible
	$(BIN)ansible-galaxy collection install -r requirements.yml -p ./collections
	@touch $@
