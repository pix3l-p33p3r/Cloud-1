# Cloud-1

Fully automated deploy of a WordPress site equivalent to Inception on a remote
Ubuntu host. **Subject in this repo is v7.1 (Ubuntu 20.04 LTS-like).** The
playbook also works on Ubuntu 22.04-like. Running the Ansible playbook is
enough: it installs Docker, limits public ports, starts the Compose stack,
enables reboot persistence, and installs WordPress.

This repository does **not** provision Scaleway, AWS, or GCP machines. Point
the inventory at a VM you already have (`ssh root@X.X.X.X`).

The stack uses **official images** and an original Compose/nginx config. It does
not reuse Docker images or Dockerfiles from `pix3l-p33p3r/Inception`.

## Architecture

```mermaid
flowchart LR
  Internet -->|22 / 80 / 443| UFW
  UFW --> nginx
  nginx -->|"/"| wordpress
  nginx -->|"/phpmyadmin/"| phpmyadmin
  wordpress --> mariadb
  phpmyadmin --> mariadb
```

| Container | Image | Process | Host ports |
| --- | --- | --- | --- |
| `cloud1-nginx` | `nginx:1.27-alpine` | nginx (TLS + URL routing) | 80, 443 |
| `cloud1-wordpress` | `wordpress:6.6-php8.2-fpm` | php-fpm | none |
| `cloud1-phpmyadmin` | `phpmyadmin:5.2-apache` | Apache/phpMyAdmin | none |
| `cloud1-mariadb` | `mariadb:10.11` | MariaDB | none |

MariaDB and phpMyAdmin are attached only to the Compose `private` network.
**They are not published on the host.** UFW allowing 22/80/443 is not enough
by itself: Docker’s iptables `DOCKER` chain bypasses UFW for published ports.
The playbook therefore never maps 3306 or phpMyAdmin, and adds a `DOCKER-USER`
filter so only 80/443 are forwarded from the public interface.

Site data is bind-mounted under `/srv/cloud-1/data/{wordpress,mariadb}` (certs
alongside). Containers use `restart: always`, and Docker is enabled at boot, so
posts, users, media, and the database survive a reboot.

## Subject v7.1 → how we prove it

| Subject requirement | How this repo proves it |
| --- | --- |
| Fully automated deploy | One playbook (`playbook.yml`). No manual Docker/apt on the VM. |
| 1 process = 1 container | Four official images: nginx, php-fpm, MariaDB, phpMyAdmin. Original Compose, not Inception Dockerfiles. |
| `docker-compose.yml` | `app/docker-compose.yml` (symlinked at repo root), copied to `/srv/cloud-1/app`. |
| Restart after reboot | `restart: always` + `systemd enable docker`. Data bind-mounted under `/srv/cloud-1/data`. |
| Persist images, users, posts, DB | WordPress and MariaDB directories survive reboot; create a post, reboot, check it. |
| Parallel multi-host | `inventory/hosts.example.ini` has two hosts; `forks = 10`. |
| Ubuntu 20.04 LTS-like, SSH + Python | Subject v7.1 target. Playbook also works on 22.04-like. Nothing else preinstalled. |
| Database not on the internet | MariaDB/phpMyAdmin publish **no** host ports. `ss -tlnp` must not show `:3306`. |
| WordPress + phpMyAdmin + SQL | Same MariaDB for WP and PMA. wp-cli installs WP, creates an author, sets `home`/`siteurl`. Admin username is not `admin`. |
| TLS | Self-signed by default; HTTP 301 → HTTPS. Let's Encrypt optional with a domain. |
| URL routing | `/` → WordPress php-fpm; `/phpmyadmin/` → PMA (`location ^~` so regex `.php` cannot steal PMA). |

After deploy, from your laptop:

```bash
ssh root@<IP> 'bash -s' < scripts/eval-check.sh
```

That script checks: no `:3306`, four site containers, WordPress HTTPS is not `install.php`, and both `/phpmyadmin/` and `/phpmyadmin/index.php` return 200.

## Common public-repo traps

Do **not** copy write-ups that vendor an Inception tree. Typical failures:

- **Dumping Inception Dockerfiles / `nginx:42` tags** — the PDF forbids reusing those images. This repo uses official images and original Compose/nginx.
- **Committing `.env`, `vault.yml`, live IPs, or SSH keys** — secrets are Ansible Vault only; `hosts.ini` is gitignored. `make secrets-check` scans **tracked** files (not gitignored ones).
- **phpMyAdmin only on the Compose network** — unpublished PMA with no nginx location is unreachable by URL. Subject requires URL routing to the correct site. PMA is proxied at `/phpmyadmin/`; it is not published on 3306 or 8080.
- **UFW 22/80/443 alone** — Docker published ports skip UFW. Never publish 3306/PMA; this playbook also filters `DOCKER-USER`.

This repository does not include Terraform and does not provision cloud VMs.

## Prerequisites

**Control node** (your laptop or workstation):

- Ansible 2.12+ (`sudo apt install ansible` or `pip3 install ansible`)
- Collections from `requirements.yml`: `community.docker`, `community.general` (`make galaxy`; the playbook fails fast if they are missing)
- SSH access to the target

**Target** (subject v7.1 assumptions):

- Ubuntu 20.04 LTS-like OS (22.04-like also works)
- SSH daemon
- Python already installed
- Nothing else is required; the playbook installs Docker, UFW, and the stack

Evaluators typically SSH **as root**. On 42-provided VMs the root username is
often the student login/email — that is a defense convention, not something
this repo hardcodes. Set `ansible_user` in `inventory/hosts.ini` to whatever
your `ssh` command uses.

## Quick start

```bash
# 0. Collections (community.docker, community.general)
ansible-galaxy collection install -r requirements.yml -p ./collections
# or: make galaxy

# 1. Inventory: replace BOTH documentation IPs with VMs you already have
cp inventory/hosts.example.ini inventory/hosts.ini
# edit ansible_host=192.0.2.10 / 192.0.2.11  (RFC 5737 TEST-NET, not live)

# 2. Secrets — Ansible Vault only. vault.yml is gitignored.
cp group_vars/all/vault.yml.example group_vars/all/vault.yml
./scripts/init-secrets.sh
ansible-vault encrypt group_vars/all/vault.yml

# 3. Connectivity, then deploy
ansible -i inventory/hosts.ini cloud1 -m ping
ansible-playbook -i inventory/hosts.ini playbook.yml --ask-vault-pass
```

`make ping` / `make deploy` wrap the same commands.

After a successful run:

- WordPress: `https://<IP>/` (self-signed certificate — accept the browser warning)
- phpMyAdmin: `https://<IP>/phpmyadmin/`
- WordPress admin: `https://<IP>/wp-admin/` (`vault_wp_admin_user` / password; not `admin`)
- WordPress author: `vault_wp_user` / password (created by wp-cli)
- phpMyAdmin login: `vault_mysql_user` / `vault_mysql_password` (or MariaDB root)

Never commit `inventory/hosts.ini`, `group_vars/all/vault.yml`, passwords, or
real IPs.

## Multi-host (parallel deploy)

`inventory/hosts.example.ini` lists **two** hosts. `ansible.cfg` sets `forks = 10`,
so every host in `[cloud1]` is deployed in parallel. Replace both
`ansible_host` values; uncomment or copy the pattern for more servers. Each
host gets its own containers and `/srv/cloud-1/data`.

## TLS and DuckDNS

Default TLS mode is a **self-signed** certificate (allowed when you have no
domain). Files go to `/srv/cloud-1/data/certs/`.

If you have a domain (DuckDNS is free):

1. Point the A record at the VM IPv4.
2. Set `cloud1_domain: your-name.duckdns.org` in `group_vars/all/vars.yml`.
3. Optional Let's Encrypt: `cloud1_tls_mode: letsencrypt` and set
   `vault_letsencrypt_email`, then re-run the playbook.
4. Optional extra hostname for phpMyAdmin at `/`: `cloud1_pma_hostname`.

## URL routing

| Request | Backend |
| --- | --- |
| `https://<host>/` | WordPress (php-fpm) |
| `https://<host>/phpmyadmin/` | phpMyAdmin |
| `http://<host>/` | 301 to HTTPS |

## Persistence and reboot

On the target:

```bash
ss -tlnp
# expect sshd (:22) and docker-proxy/nginx (:80, :443)
# 3306 and phpMyAdmin must not appear

docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
ssh root@<IP> 'bash -s' < scripts/eval-check.sh
```

1. Create a WordPress post (and optionally upload an image).
2. Reboot: `ssh root@<IP> reboot` (wait, then SSH back).
3. `ss -tlnp` still shows only sshd + nginx ports; `https://<IP>/` still has
   the post, media, and users.
4. `docker ps` shows the four site containers running again (`restart: always`
   + Docker enabled at boot + bind mounts under `/srv/cloud-1/data`).

## Verify checklist (peer evaluation)

- [ ] Only the playbook was used against a fresh Ubuntu 20.04-like SSH host
- [ ] `https://<IP>/` serves WordPress; `/phpmyadmin/` serves phpMyAdmin
- [ ] `ss -tlnp` shows sshd and nginx/docker-proxy on 80/443 — not 3306
- [ ] Reboot keeps the site and its data
- [ ] A second host in `[cloud1]` can be deployed with the same playbook
- [ ] TLS is enabled (self-signed or Let's Encrypt)
- [ ] `scripts/eval-check.sh` passes on the target
- [ ] No secrets, vault files, or real IPs are committed (`make secrets-check`)

## Project layout

```
ansible.cfg
playbook.yml                     # main playbook (site.yml imports it)
requirements.yml                 # ansible-galaxy collections
inventory/hosts.example.ini      # two documentation hosts; copy to hosts.ini
group_vars/all/vars.yml          # non-secret defaults
group_vars/all/vault.yml.example # copy, fill, encrypt; never commit vault.yml
roles/common/                    # apt packages
roles/docker/                    # Docker Engine + Compose plugin, enabled at boot
roles/firewall/                  # UFW 22/80/443 + DOCKER-USER filter
roles/app/                       # compose, nginx, TLS, WP install, verify
app/docker-compose.yml           # required compose file (symlinked at repo root)
scripts/eval-check.sh            # run on the target after deploy
scripts/secrets-check.sh         # make secrets-check (tracked files only)
```

## Makefile

| Target | Action |
| --- | --- |
| `make galaxy` | Install collections into `./collections` |
| `make inventory` | Copy the example inventory |
| `make secrets` | Generate `vault.yml` |
| `make encrypt` | `ansible-vault encrypt` |
| `make ping` | Connectivity check |
| `make deploy` | Playbook with `--ask-vault-pass` |
| `make syntax` | `--syntax-check` |
| `make secrets-check` | Fail if tracked files look like secrets |

## Notes

- Secrets live in Ansible Vault only. `vault.yml`, `.env`, and `inventory/hosts.ini`
  are gitignored.
- You are responsible for any cloud bill. Stop instances you are not using.
- Re-running the playbook is idempotent: WordPress is installed only once, and
  existing `/srv/cloud-1/data` is reused.
