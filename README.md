# Cloud-1

Ansible deploys a WordPress site (nginx, php-fpm, MariaDB, phpMyAdmin) on Ubuntu 20.04. One service per container. The site comes back after a reboot, and the posts, accounts and uploads stay on disk.

```
Internet -- 80/443 --> lb (nginx, TLS)
                         |-- random --> web-1 (nginx) --> web-1-wp (php-fpm) --+
                         |-- random --> web-2 (nginx) --> web-2-wp (php-fpm) --+--> MariaDB
                         +-- /phpmyadmin/ --> phpMyAdmin ------------------------+
Every web container and phpMyAdmin share one WordPress directory and one database.
Only lb publishes ports. The database network has no route to the internet.
```

## Deploy

On your machine (the server only needs Ubuntu 20.04, SSH and Python):

```sh
make env
```

Edit `inventory/hosts.ini` (it is gitignored). One line per server. The playbook runs them in parallel (`forks = 10`).

```
[cloud1]
cloud1-1 ansible_host=<IP> ansible_user=root
```

```sh
make deploy
```

`make deploy` prints the logins. They also sit in `~/.config/cloud-1/credentials.txt` (mode 600). Show them again with `make creds`.

Open `https://<IP>/`. The certificate is self-signed (the browser warning is expected). WordPress is `/`, phpMyAdmin is `/phpmyadmin/`.

Passwords live only in the gitignored `.env`, linked from `~/.config/cloud-1/` so a fresh clone does not lose them. Nothing in git is a live password.

```sh
git check-ignore -v .env inventory/hosts.ini
./scripts/secrets-check.sh
```

`.env.example` is a template. On a public address the playbook rejects empty passwords, passwords shorter than 8 characters, a password equal to the login, and any WordPress user whose name contains `admin`.

Changing a password in `.env` after the first deploy does not change the password already stored in MariaDB.

## Defense, in the order of the scale

Replace `<IP>` with the server. Logins come from `make creds`.

### 1. Front

Open `https://<IP>/`, click through the pages, refresh.

The footer says `Served by web-N (<IP>)`. The node name changes. The IP stays the same, because both nodes are on this server. Each node alone: `https://<IP>/_node/web-1/` and `https://<IP>/_node/web-2/`.

### 2. Two servers, random, database separate

```sh
for i in $(seq 20); do curl -ksI https://<IP>/ | grep -i x-served-by; done
docker ps --format '{{.Names}} {{.Ports}}'
```

You should see both `web-1` and `web-2`. `cloud1-mariadb` has no published port. `make demo` checks the same thing.

Say this: the school gives one machine. The two "servers" the scale asks for are two web containers behind the load balancer. A second line in the inventory deploys a whole extra copy, in parallel, on another machine.

### 3. CDN

View source. The stylesheet is:

```html
<link rel='stylesheet' id='cloud1-cdn-normalize-css' href='https://cdn.jsdelivr.net/npm/normalize.css@8.0.1/normalize.css' />
```

A CDN serves that file from a cache close to the visitor, so this server does not.

### 4. Sessions

Log in at `https://<IP>/wp-admin/` and refresh about ten times. The footer node changes. You stay logged in.

Why: every node uses the same `wp-config.php` (same salts) and the same database. The cookie is valid on all of them.

### 5. Synchronization

In wp-admin, create a post, upload an image, publish. Refresh until the other node serves the page. The text and the image are both there.

Why: one shared folder (`/srv/cloud-1/data/wordpress`) and one database.

### 6. Diagram

Use the diagram at the top. Only `lb` is on the internet. web, phpMyAdmin and MariaDB are not. MariaDB is on an internal Docker network.

### 7. Scalability

```sh
make deploy N=4
make deploy N=2
```

`N=4` starts `web-3` and `web-4` and rewrites the load balancer. `N=2` removes them. The site stays up. Open `/_node/web-3/` while four nodes are running, then show it gone after `N=2`.

This is on demand. It does not watch traffic, and it does not create virtual machines in the provider console. A real autoscaler would be more machines, which costs money. This project is meant to stay inside the free credit.

### 8. High availability

```sh
docker kill cloud1-web-1
curl -ksI -o /dev/null -w '%{http_code}\n' https://<IP>/
```

The site still answers from `web-2`. Docker does not restart a container you killed. Within about a minute `cloud1-health.timer` starts it again. To show it immediately:

```sh
/usr/local/sbin/cloud1-health
docker ps --filter name=cloud1-web-1
```

Kill both web containers. The next health run starts both. The timer is `OnBootSec=2min` and then every minute.

```sh
journalctl -u cloud1-health --no-pager -n 20
```

That journal line is the notification. An e-mail is sent only when `ALERT_EMAIL` and `SMTP_*` are set in `.env` before deploy. The SMTP connection checks the server certificate.

### 9. Database failure

```sh
docker stop cloud1-mariadb
```

The site errors. The files are still in `/srv/cloud-1/data/mariadb`.

```sh
docker start cloud1-mariadb
```

The site comes back with the same posts. A crash is the same path: `restart: always` starts MariaDB, and the volume is still there.

If the disk itself is lost, the nightly dump (03:15, seven kept) is the copy:

```sh
systemctl list-timers cloud1-backup.timer
make backup
make restore FILE=~/.config/cloud-1/backups/<dump>.sql.gz
```

That is a manual restore, and you lose at most a day.

### 10. Security

```sh
ufw status verbose
ss -tlnp
nmap -Pn <IP>
```

You want 22, 80 and 443 only. 3306 and 9000 must not appear. HTTP redirects to HTTPS. TLS is 1.2 and 1.3.

Before this question, restrict SSH to the evaluator's address and deploy again:

```yaml
# group_vars/all/vars.yml
cloud1_ssh_allowed_cidrs:
  - "<their-ipv4>/32"
```

```sh
make deploy
ufw status
```

`Anywhere` on port 22 should be gone. Docker's own firewall bypasses UFW, so `roles/firewall` rebuilds the `DOCKER-USER` chain: established traffic, then ports 80 and 443, then drop the rest from the public interface. A failure of that script cannot stop Docker (`ExecStartPost=-`).

The database accepts connections only from the web php-fpm containers and phpMyAdmin, on the internal `data` network.

Dotfiles (`/.env`, `/.git`) are denied on each web node, in a location that is checked before PHP.

### 11. Cost

One small server. No managed load balancer, no extra machine, no domain purchase. Under 3 GB of RAM the playbook adds a 2 GB swap file. Delete the server when the defense is over.

### Reboot

```sh
reboot
```

Wait for SSH. `make check` should pass. Log in: the post and the image are still there.

`systemctl is-enabled docker` is `enabled`. Every service in the compose file has `restart: always`. Data is under `/srv/cloud-1/data`, not inside the container filesystem.

## Subject checklist

| Requirement | Where |
| --- | --- |
| Automated, Ubuntu 20.04 with SSH and Python only | `make deploy`, `playbook.yml` |
| Several servers in parallel | one inventory line each, `forks = 10` |
| Restart after reboot, data kept | `restart: always`, volumes under `/srv/cloud-1/data` |
| One process per container, official images | `docker ps`, compose file |
| Database not reachable from the internet | no published port, internal network, `make check` fails otherwise |
| WordPress, phpMyAdmin and MariaDB work together | `/` and `/phpmyadmin/` |
| `docker-compose.yml` in the repository | repo root, generated from `roles/app/templates/docker-compose.yml.j2` |
| TLS when possible | self-signed, or Let's Encrypt when `cloud1_domain` is set and `cloud1_tls_mode: letsencrypt` |
| URL chooses the site | `/` WordPress, `/phpmyadmin/` phpMyAdmin |

There is no bonus in subject v7.1.

Let's Encrypt: set `cloud1_domain` to a name that points at the server (DuckDNS is free) and `cloud1_tls_mode: letsencrypt` in `group_vars/all/vars.yml`, then `make deploy`. A deploy hook copies the renewed certificate and reloads nginx.

## Commands

```
make env       random logins into .env
make deploy    install, then print logins (N=4 for four web nodes)
make creds     print logins again
make check     checks on the server
make demo      balancing, session, upload, ports
make backup    database dump
make restore FILE=<dump>
make local     Ubuntu 20.04 VirtualBox VM, then the same playbook
make down      delete that VM
```

## Files

```
playbook.yml                          common, docker, firewall, app
roles/app/templates/docker-compose.yml.j2
roles/app/templates/nginx-lb.conf.j2
roles/app/templates/nginx-node.conf.j2
roles/app/files/cloud1-node.php       footer and CDN stylesheet
docker-compose.yml                    same template, two nodes, for reading
inventory/hosts.example.ini           copy is created as hosts.ini; do not commit real IPs
```
