.PHONY: help env pretest deploy demo check test eval creds backup restore local down link setup compose
.DEFAULT_GOAL := help

N ?= 2
VMS ?= 1

help:
	@printf '%s\n' \
		'make pretest' \
		'make deploy (asks for the server IP, N=4 adds web nodes)' \
		'make test' \
		'make demo' \
		'make check' \
		'make creds' \
		'make backup' \
		'make restore FILE=' \
		'make local' \
		'make down'

env:
	./scripts/env.sh $(if $(FORCE),--force)

pretest:
	./scripts/pretest.sh

deploy:
	./scripts/deploy.sh $(N)

demo:
	./scripts/demo.sh

check:
	./scripts/check.sh

test:
	./scripts/eval.sh

eval:
	./scripts/eval.sh

creds:
	./scripts/show-creds.sh $(if $(filter json,$(FORMAT)),--json)

backup:
	./scripts/backup.sh

restore:
	./scripts/restore.sh '$(FILE)'

local:
	./scripts/local-vm.sh up $(VMS)

down:
	./scripts/local-vm.sh down

link:
	./scripts/link-config.sh

setup:
	./scripts/ensure-ansible.sh

compose:
	./scripts/render-compose.sh
