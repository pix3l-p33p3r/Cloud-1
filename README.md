# Cloud-1

Automated deployment of an Inception-like WordPress stack (nginx, WordPress, phpMyAdmin, MariaDB) with Ansible and Docker Compose. Subject v7.1.

## Quick start

**Cloud server (used for the defense).** The control machine needs Python 3.10+.

```sh
make setup
```

This installs Ansible and creates `.env` and `inventory/hosts.ini`. Put your server IP and SSH user in `inventory/hosts.ini`, and strong passwords in `.env` (see below). Then deploy:

```sh
make deploy
```

Keep one line per server under `[cloud1]` in the inventory. `make setup` never overwrites your files.

**Local rehearsal** (VirtualBox, `xorriso`, `curl`, `ssh`, about 6 GB free):

```sh
make
```

`make` creates an Ubuntu 20.04 VM at `192.168.56.10`, deploys to it and checks it. `make down` deletes the VM. `make deploy` is only for cloud servers.

`make VMS=2` creates two VMs. Disks go to `/goinfre/<user>/cloud-1-vm`, else `/var/tmp`; set `CLOUD1_CACHE` to change this.

## Credentials and what to fill in

This is a learning project, so the example credentials are written here.

### Local VM: nothing to fill in

`make` creates `.env` with these values.

| Where | Address | User | Password |
| --- | --- | --- | --- |
| WordPress admin | `https://192.168.56.10/wp-admin/` | `boss` | `boss` |
| WordPress author | `https://192.168.56.10/wp-admin/` | `wpauthor` | `wpauthor` |
| phpMyAdmin | `https://192.168.56.10/phpmyadmin/` | `wpuser` | `wpuser` |
| phpMyAdmin (database root) | `https://192.168.56.10/phpmyadmin/` | `root` | `root` |

### Cloud server: two files to fill in

Run `make setup` first. It creates both files.

**1. `inventory/hosts.ini`**: put your server IP and SSH user.

```ini
[cloud1]
cloud1-1 ansible_host=<server IP> ansible_user=root

[cloud1:vars]
ansible_python_interpreter=/usr/bin/python3
```

**2. `.env`**: the short passwords above are refused on a public address. Replace each `<strong-password>` placeholder with a unique random value (for example from `openssl rand -base64 18`):

```sh
MYSQL_ROOT_PASSWORD=<strong-password>
MYSQL_DATABASE=wordpress
MYSQL_USER=wpuser
MYSQL_PASSWORD=<strong-password>
WP_ADMIN_USER=boss
WP_ADMIN_PASSWORD=<strong-password>
WP_ADMIN_EMAIL=boss@example.com
WP_USER=wpauthor
WP_USER_PASSWORD=<strong-password>
WP_USER_EMAIL=author@example.com
LETSENCRYPT_EMAIL=
```

Rules the playbook checks:

- No password is empty, no value contains `{{`, and no WordPress username contains `admin`.
- On a public address, each password has 8 characters or more, differs from the login name, and is not a placeholder.

Set the passwords **before the first deploy**. Changing them later does not update the database. On the local VM, apply new values with `make down && make`.

**Optional SSH IP restriction**: to allow SSH only from known IPs instead of anywhere, set `cloud1_ssh_allowed_cidrs` in `group_vars/all/vars.yml` (or pass `-e '{"cloud1_ssh_allowed_cidrs":["<your-ip>/32"]}'` to `ansible-playbook`).

## Architecture

```mermaid
flowchart LR
  PC["Your PC: Ansible"] -- SSH --> Server
  Internet -- "22, 80, 443 only" --> FW["UFW + DOCKER-USER"]
  subgraph Server
    FW --> nginx
    nginx -- "/ (FastCGI :9000)" --> wordpress
    nginx -- "/phpmyadmin/ (HTTP :80)" --> phpmyadmin
    wordpress -- ":3306" --> mariadb
    phpmyadmin -- ":3306" --> mariadb
  end
```

| Container | Image | Published ports | Data on the server |
| --- | --- | --- | --- |
| `cloud1-nginx` | `nginx:1.27-alpine` | 80, 443 | `/srv/cloud-1/data/certs` (read only) |
| `cloud1-wordpress` | `wordpress:6.6-php8.2-fpm` | none | `/srv/cloud-1/data/wordpress` |
| `cloud1-phpmyadmin` | `phpmyadmin:5.2-apache` | none | none |
| `cloud1-mariadb` | `mariadb:10.11` | none | `/srv/cloud-1/data/mariadb` |

| File | Job |
| --- | --- |
| `playbook.yml` | checks the inputs, then runs the four roles |
| `roles/common` | base packages |
| `roles/docker` | Docker Engine and Compose, started at boot |
| `roles/firewall` | UFW and the `DOCKER-USER` rules |
| `roles/app` | TLS, nginx config, Compose stack, WordPress setup, final checks |
| `app/docker-compose.yml` | the services, networks and volumes |
| `group_vars/all/vars.yml` | settings; reads credentials from `.env` |

## About older Cloud-1 evaluation scales

Older evaluation scales for Cloud-1 graded a load-balanced, autoscaled site with a CDN and a separate database host. Subject v7.1 asks for none of this: it asks for an automated, Compose-based deployment that can target several servers in parallel. Ask your evaluator to use the v7.1 scale. If a question from an older scale comes up:

| Old scale item | In v7.1? | Honest answer here |
| --- | --- | --- |
| Log in as root, named after your login or email | Not stated | Use the account your provider or 42 gives you; ask staff if a name is required |
| Site is a working WordPress | Yes | Step 3 |
| Two servers, visitors sent randomly to one | No | Several servers can be deployed in parallel, each an independent site |
| Database separate from web servers | No | Separate container, same server |
| CSS served from a CDN | No | Not done. A CDN serves static files from places near the visitor and unloads the server |
| Session kept across instances | No | One instance per site |
| Post and image visible on all instances | Partly | Post and image work and persist; servers do not share them |
| Architecture diagram in the repository | Good practice | Diagram above |
| Autoscaling | No | Not done. It adds or removes servers behind a load balancer according to load |
| Replacement of a failed server, alerts | No | Not done. Containers restart automatically; a lost server is redeployed with `make deploy` |
| Database failure | Partly | Step 9 |
| Only 80/443 public, SSH restricted to known IPs | Partly | Database is closed. SSH (22) can be restricted via `cloud1_ssh_allowed_cidrs` |
| Cost control | Yes | Step 11 |

## Before the defense

- [ ] Server(s) running, and `ssh root@<IP>` works with your key. Two servers let you show parallel deployment.
- [ ] `inventory/hosts.ini` and `.env` filled. On a public address the playbook refuses short passwords, placeholders, and passwords equal to the login name.
- [ ] Rehearse every step below on the real server, including Let's Encrypt if you use a domain.
- [ ] `git status` is clean and everything is pushed.

Optional domain and trusted certificate: point a name (for example from DuckDNS) at the server, then set `cloud1_domain` and `cloud1_tls_mode: letsencrypt` in `group_vars/all/vars.yml`. One domain means one server.

## Defense, step by step

Set the server address once in your terminal. The commands below use `$IP`. For a cloud server, put its IP instead.

```sh
export IP=192.168.56.10
```

On the local VM, `ssh` also needs the VM key. Run these two lines too, so that the `ssh` commands below work as written. If you rebuilt the VM, the second line removes the old host key.

```sh
alias ssh='ssh -i /goinfre/$USER/cloud-1-vm/id_ed25519'
ssh-keygen -R $IP
```

### 1. Repository and secrets

**Asked:** "Is this your repository? Are there passwords or keys in it?"

**Do:**
```sh
git clone -b "$(git branch --show-current)" "$(git remote get-url origin)" /tmp/cloud-1-check
cd /tmp/cloud-1-check
./scripts/secrets-check.sh
git ls-files
cd -
```

**Know:** `.env` and `inventory/hosts.ini` are in `.gitignore`. Only `.env.example` and `hosts.example.ini` are committed. The example passwords are public, so a public server must use others.

### 2. Automated deployment

**Asked:** "Deploy the site with your script only."

**Do:** `make deploy`, then run it a second time.

**Know:**
- Ansible connects over SSH. The server needs only SSH and Python.
- *Inventory* lists the servers, *playbook* lists what to do, *roles* group the tasks.
- *Idempotent*: a task changes something only if needed, so the second run reports `changed=0`.
- Order: checks, packages, Docker, firewall, certificate, Compose, WordPress setup (wp-cli), verification.

### 3. The site works

**Asked:** "Show the WordPress site and the database."

**Do:** open `https://$IP/`, log in at `https://$IP/wp-admin/`, publish a post with a photo. Open `https://$IP/phpmyadmin/`, log in with the database user, and show the post in the `wp_posts` table.

**Know:** the browser warns because the certificate is self-signed. Logins are in `.env`.

### 4. URL routing

**Asked:** "Does each URL reach the correct service?"

**Do:**
```sh
curl -sI http://$IP/ | head -3
curl -sk -o /dev/null -w '%{http_code}\n' https://$IP/
curl -skI https://$IP/phpmyadmin
```

Expected: a 301 redirect to HTTPS, then `200`, then a 301 redirect to `/phpmyadmin/`.

**Know:** nginx is a *reverse proxy*. It sends PHP to WordPress with FastCGI and `/phpmyadmin/` to phpMyAdmin with HTTP. `location ^~` stops the PHP rule from capturing phpMyAdmin pages.

### 5. TLS

**Asked:** "Do you use TLS?"

**Do:**
```sh
echo | openssl s_client -connect $IP:443 2>/dev/null | openssl x509 -noout -subject -dates
```

**Know:** TLS encrypts the traffic. A self-signed certificate encrypts but does not prove identity. Let's Encrypt proves control of a domain name and needs one. Only TLS 1.2 and 1.3 are accepted.

### 6. Containers and Compose

**Asked:** "Show your containers and your `docker-compose.yml`. Why separate containers?"

**Do:** `ssh root@$IP docker ps`, then open `app/docker-compose.yml`.

**Know:**
- One service per container: each can be restarted, updated and inspected alone.
- Containers find each other by service name on a Docker network.
- `public` and `private` networks: only nginx is on `public`.
- *Volumes* keep data outside the containers.
- `restart: always`, `healthcheck`, and `depends_on` (WordPress waits for a healthy database).
- Official images with our own Compose file and nginx config. No Inception images are reused.

### 7. Reboot and persistence

**Asked:** "Reboot the server. Is the site back, with its content?"

**Do:**
```sh
ssh root@$IP reboot
```

Wait about a minute, then reload the site and the post from step 3.

**Know:** Docker starts at boot, `restart: always` brings the containers back, and the data is in `/srv/cloud-1/data` on the server disk.

**Show a crash as well:**
```sh
ssh root@$IP "docker exec cloud1-wordpress sh -c 'kill 1'"
ssh root@$IP docker ps
```

The container is running again.
Use this, not `docker kill`: Docker does not restart a container you stop by hand.

### 8. Security

**Asked:** "Can I reach the database from the internet?"

**Do:**
```sh
for p in 22 80 443 3306 9000; do nc -z -w 3 $IP $p && echo "$p open" || echo "$p closed"; done
ssh root@$IP 'ufw status; iptables -S DOCKER-USER; ss -tln'
```

Expected: 22, 80 and 443 open; 3306 and 9000 closed.

**Know:** the database publishes no port and is only on the private network. Docker writes its own firewall rules that bypass UFW, so `DOCKER-USER` filters that traffic too. Passwords are hidden from Ansible output (`no_log`).

### 9. Database failure

**Asked:** "What happens if the database goes down?"

**Answer:**
- Container crash: it restarts automatically with the same data.
- Server reboot: same.
- Server or disk lost: the data is lost unless you have a backup. There is no automatic backup.

**Manual backup:**
```sh
ssh root@$IP 'docker exec cloud1-mariadb sh -c "mariadb-dump -uroot -p\"\$MYSQL_ROOT_PASSWORD\" wordpress"' > ~/wordpress-backup.sql
```

### 10. Several servers in parallel

**Asked:** "Deploy on more than one server."

**Do:** add a second line under `[cloud1]` in `inventory/hosts.ini`, run `make deploy`.

**Know:** Ansible runs each task on all servers at the same time (`forks = 10` in `ansible.cfg`). Each server is an independent site with its own data.

### 11. Cost

**Asked:** "How did you size the server? What does it cost?"

**Do:** show your provider console: server type, price, remaining credit.

**Know:** a small instance (2 GB of memory) is enough for this stack. Stop or delete servers you do not use.

## Questions to expect

| Question | Short answer |
| --- | --- |
| Why Ansible and not a shell script? | No agent on the server, idempotent, many servers at once |
| Container or virtual machine? | A container shares the host kernel and is lighter; a VM runs its own kernel |
| Image or container? | The image is the read-only template; the container is a running instance |
| Why is nginx not in the WordPress container? | One service per container; nginx serves files and passes PHP to PHP-FPM |
| Why does `.env` stay out of git? | It holds the passwords |
| You changed a password in `.env` and the site broke. Why? | The database keeps the password from its first start |
| Why a `.venv` with an older Ansible? | Ansible 2.20 cannot manage Python 3.8, which Ubuntu 20.04 ships |

## Checks

The first command looks for secrets in tracked files. The second checks containers, routing and the closed database port.

```sh
./scripts/secrets-check.sh
ssh root@$IP 'bash -s' < scripts/eval-check.sh
```

## After the defense

Delete the servers in your provider console. A forgotten server keeps costing money.
