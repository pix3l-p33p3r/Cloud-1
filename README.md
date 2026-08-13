# Cloud-1

Fully automated deploy of a WordPress site equivalent to Inception on a remote
Ubuntu 20.04 LTS-like host. Running the Ansible playbook is enough: it installs
Docker, opens only SSH/HTTP/HTTPS, starts the Compose stack, enables reboot
persistence, and installs WordPress.

This repository does **not** provision Scaleway, AWS, or GCP machines. Point
the inventory at a VM you already have (`ssh root@X.X.X.X`).

The stack uses **official images** and an original Compose/nginx config. It does
not reuse Docker images or Dockerfiles from `pix3l-p33p3r/Inception`.

## Architecture

```mermaid
flowchart LR
  Internet -->|22 / 80 / 443 only| UFW
  UFW --> nginx
  nginx -->|"/"| wordpress
  nginx -->|"/phpmyadmin/"| phpmyadmin
  wordpress --> mariadb
  phpmyadmin --> mariadb
```

| Container | Image | Process | Published ports |
| --- | --- | --- | --- |
| `cloud1-nginx` | `nginx:1.27-alpine` | nginx (TLS + URL routing) | 80, 443 |
| `cloud1-wordpress` | `wordpress:6.6-php8.2-fpm` | php-fpm | none |
| `cloud1-phpmyadmin` | `phpmyadmin:5.2-apache` | Apache/phpMyAdmin | none |
| `cloud1-mariadb` | `mariadb:10.11` | MariaDB | none |

MariaDB listens only on the Compose `private` network. It is not published on
the host, so it is not reachable from the internet. WordPress and phpMyAdmin
both use the same MariaDB instance.

Site data is bind-mounted under `/var/lib/cloud-1` (`wordpress/`, `mariadb/`,
`certs/`). Containers use `restart: always`, and Docker is enabled as a systemd
service, so the site comes back after a reboot with posts, users, media, and
the database intact.

## Prerequisites

**Control node** (your laptop or workstation):

- Ansible 2.12+ (`sudo apt install ansible` or `pip3 install ansible`)
- SSH access to the target with a key (the 42/Scaleway default is `ssh root@IP`)

**Target** (the only assumptions from the subject):

- Ubuntu 20.04 LTS-like OS
- SSH daemon
- Python already installed
- Nothing else is required; the playbook installs Docker, UFW, and the stack

## Quick start

```bash
# 1. Inventory: set the IPv4 of your existing VM
cp inventory/hosts.example.ini inventory/hosts.ini
# edit ansible_host=REPLACE_WITH_IPV4  (and ansible_user if you are not root)

# 2. Secrets (gitignored). Random passwords:
chmod +x scripts/init-secrets.sh
./scripts/init-secrets.sh
# edit vault_wp_admin_email in group_vars/all/vault.yml if you want

# 3. Optional but recommended: encrypt secrets
ansible-vault encrypt group_vars/all/vault.yml

# 4. Deploy (use deploy-plain if vault.yml is not encrypted)
make ping
make deploy          # prompts for the vault password
# make deploy-plain  # unencrypted vault.yml
```

Equivalent without Make:

```bash
ansible-playbook -i inventory/hosts.ini site.yml --ask-vault-pass
```

After a successful run:

- WordPress: `https://<IP>/` (self-signed certificate — accept the browser warning)
- phpMyAdmin: `https://<IP>/phpmyadmin/`
- WordPress admin: `https://<IP>/wp-admin/` with `vault_wp_admin_user` / `vault_wp_admin_password`
- phpMyAdmin login: `vault_mysql_user` / `vault_mysql_password` (or MariaDB root)

`inventory/hosts.ini` and `group_vars/all/vault.yml` are gitignored. Do not
commit real IPs, passwords, or keys.

## Multi-host (parallel deploy)

Every host in the `[cloud1]` group is deployed in parallel (`forks = 10` in
`ansible.cfg`). Uncomment or add hosts in `inventory/hosts.ini`:

```ini
[cloud1]
cloud1-1 ansible_host=203.0.113.10 ansible_user=root
cloud1-2 ansible_host=203.0.113.11 ansible_user=root
```

Then run the same playbook once. Each server gets its own containers and
`/var/lib/cloud-1` data.

## TLS and DuckDNS

Default TLS mode is a **self-signed** certificate (allowed by the subject when
you have no domain). The playbook writes it to `/var/lib/cloud-1/certs/`.

If you have a domain (DuckDNS is free):

1. Create a DuckDNS hostname and point its A record at the VM IPv4.
2. Set `cloud1_domain: your-name.duckdns.org` in `group_vars/all/vars.yml`.
3. Optional Let's Encrypt (public HTTP-01 on port 80):

   ```yaml
   cloud1_tls_mode: letsencrypt
   ```

   and set `vault_letsencrypt_email` in `vault.yml`. Re-run the playbook.

4. Optional extra hostname for phpMyAdmin at `/` instead of `/phpmyadmin/`:

   ```yaml
   cloud1_pma_hostname: pma.your-name.duckdns.org
   ```

   That name needs its own DNS record. Path-based routing always remains
   available.

## URL routing

nginx terminates TLS and routes by URL:

| Request | Backend |
| --- | --- |
| `https://<host>/` | WordPress (php-fpm) |
| `https://<host>/phpmyadmin/` | phpMyAdmin |
| `http://<host>/` | 301 to HTTPS |
| `https://<pma-hostname>/` | phpMyAdmin (only if `cloud1_pma_hostname` is set) |

## Persistence and reboot

To confirm after deploy:

```bash
ssh root@<IP> 'docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"'
ssh root@<IP> 'ss -lnt | grep -E ":80|:443|:3306" || true'
```

You should see 80/443 on nginx and **no** host listener on 3306.

1. Create a WordPress post (and optionally upload an image).
2. Reboot: `ssh root@<IP> reboot` (wait, then SSH back).
3. Open `https://<IP>/` — the post, media, and users are still there.
4. `docker ps` shows the four site containers running again.

## Verify checklist (peer evaluation)

- [ ] Only the playbook was used against a fresh Ubuntu-like SSH host
- [ ] `https://<IP>/` serves WordPress
- [ ] `https://<IP>/phpmyadmin/` serves phpMyAdmin and can see the WordPress database
- [ ] MariaDB is not reachable from the internet (no `-p 3306:3306`, UFW default deny)
- [ ] Reboot keeps the site and its data
- [ ] A second host in `[cloud1]` can be deployed with the same playbook
- [ ] TLS is enabled (self-signed or Let's Encrypt)
- [ ] No secrets or real IPs are committed

## Project layout

```
ansible.cfg
site.yml                         # playbook
inventory/hosts.example.ini      # copy to hosts.ini
group_vars/all/vars.yml          # non-secret defaults
group_vars/all/vault.yml.example # copy to vault.yml
roles/common/                    # packages, Docker Engine + Compose plugin
roles/firewall/                  # UFW: 22, 80, 443
roles/app/                       # compose, nginx, TLS, WP install, verify
app/docker-compose.yml           # required compose file (also linked at repo root)
docker-compose.yml               # symlink to app/docker-compose.yml
```

## Makefile

| Target | Action |
| --- | --- |
| `make inventory` | Copy the example inventory |
| `make secrets` | Generate `vault.yml` |
| `make encrypt` | `ansible-vault encrypt` |
| `make ping` | Connectivity check |
| `make deploy` | Playbook with `--ask-vault-pass` |
| `make deploy-plain` | Playbook without vault prompt |
| `make syntax` | `--syntax-check` |

## Notes

- Do not leave API keys, SSH private keys, or database passwords in a public
  repo. `vault.yml`, `.env`, and `inventory/hosts.ini` are gitignored.
- You are responsible for any cloud bill. Stop instances you are not using.
- Re-running the playbook is idempotent: WordPress is installed only once, and
  existing `/var/lib/cloud-1` data is reused.
