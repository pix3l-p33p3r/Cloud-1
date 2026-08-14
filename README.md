# Cloud-1

Ansible deploy of an Inception-equivalent WordPress stack on Ubuntu. Subject v7.1. Official images, original Compose. Does not provision cloud VMs.

## Build

Control node:

```sh
make galaxy
cp inventory/hosts.example.ini inventory/hosts.ini
# set both ansible_host values to real VMs
make secrets
make encrypt
make ping
make deploy
```

Same thing without Make: `ansible-galaxy collection install -r requirements.yml -p ./collections`, then `ansible-playbook -i inventory/hosts.ini playbook.yml --ask-vault-pass`.

Target: Ubuntu 20.04-like (22.04-like works), SSH + Python only. Evaluators usually SSH as root.

## Subject example

After deploy:

```
https://<IP>/              WordPress
https://<IP>/phpmyadmin/   phpMyAdmin
https://<IP>/wp-admin/     WP admin (not the user "admin")
http://<IP>/               301 to HTTPS
```

```sh
ssh root@<IP> 'bash -s' < scripts/eval-check.sh
```

That check: no `:3306`, four containers, WordPress is not `install.php`, `/phpmyadmin/` and `/phpmyadmin/index.php` return 200.

## Options

| Make target | Action |
| --- | --- |
| `make galaxy` | install collections |
| `make inventory` | copy example inventory |
| `make secrets` | generate `vault.yml` |
| `make encrypt` | ansible-vault encrypt |
| `make ping` | connectivity |
| `make deploy` | playbook `--ask-vault-pass` |
| `make syntax` | `--syntax-check` |
| `make secrets-check` | fail if tracked files look like secrets |

TLS: self-signed by default. Domain + `cloud1_tls_mode: letsencrypt` for Let's Encrypt. Two hosts in the example inventory; `forks = 10`.

## Tests

```sh
make syntax
make secrets-check
ssh root@<IP> 'bash -s' < scripts/eval-check.sh
```

There is no unit-test suite. The proof is a fresh VM, a second playbook run, and a reboot.

## What this is

Subject v7.1: automate Inception-equivalent WordPress with Ansible. One process per container, Compose required, persist across reboot, only 22/80/443 from the internet, URL routing, no hardcoded secrets, no Inception image dump.

This repo does **not** run Terraform and does **not** create Scaleway/AWS/GCP boxes. You already have `ssh root@X.X.X.X`.

## Pipeline

playbook → common / docker / firewall / app → Compose up → wp-cli → verify

```mermaid
flowchart LR
  Internet -->|"22 / 80 / 443"| UFW
  UFW --> nginx
  nginx -->|"/"| wordpress
  nginx -->|"/phpmyadmin/"| phpmyadmin
  wordpress --> mariadb
  phpmyadmin --> mariadb
```

| Container | Image | Host ports |
| --- | --- | --- |
| cloud1-nginx | nginx:1.27-alpine | 80, 443 |
| cloud1-wordpress | wordpress:6.6-php8.2-fpm | none |
| cloud1-phpmyadmin | phpmyadmin:5.2-apache | none |
| cloud1-mariadb | mariadb:10.11 | none |

| Role | Job |
| --- | --- |
| `roles/common` | apt |
| `roles/docker` | Engine + Compose plugin, enabled at boot |
| `roles/firewall` | UFW 22/80/443 + DOCKER-USER |
| `roles/app` | compose, nginx `^~ /phpmyadmin/`, TLS, wp-cli, verify |

MariaDB/PMA are on the Compose `private` network only. Docker's `DOCKER` chain bypasses UFW, so 3306 is never published and `DOCKER-USER` is re-armed after Docker restarts.

## Layout

```
ansible.cfg playbook.yml requirements.yml Makefile
inventory/hosts.example.ini
group_vars/all/vars.yml
group_vars/all/vault.yml.example
roles/{common,docker,firewall,app}/
app/docker-compose.yml
scripts/eval-check.sh
scripts/secrets-check.sh
Cloud-1.subject.pdf
```

`inventory/hosts.ini` and `vault.yml` are gitignored.

## What works / what does not

Works: official images, vault, two-host inventory, unpublished DB, UFW + DOCKER-USER, self-signed TLS, optional LE, wp-cli admin + author, `home`/`siteurl` refresh, `/phpmyadmin/index.php` via `^~`.

Does not: provision VMs, reuse Inception Dockerfiles, commit live IPs or `.env`.

Public-repo traps that fail a defense: Inception `nginx:42` tags, PMA on 8080, published 3306, `location /phpmyadmin/` without `^~` (WP regex steals `index.php`).

## Defense notes

- SSH as root with login/email as the root name if that is the campus rule.
- `ss -tlnp`: sshd + nginx 80/443, no 3306.
- Create a post, reboot, post still there.
- Second playbook run must not break the stack.
- `make secrets-check` on tracked files.
- You pay for leftover VMs.
