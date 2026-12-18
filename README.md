# ☁️ Cloud-1 — deploying WordPress so you can stop f*cking it up by hand

![clown](./ressource/memes/clown-makeup.jpg)

![ansible](https://img.shields.io/badge/deploy-Ansible-black?logo=ansible)
![docker](https://img.shields.io/badge/runs-Docker%20Compose-2496ED?logo=docker&logoColor=white)
![nodes](https://img.shields.io/badge/web%20nodes-2%2B-success)
![tls](https://img.shields.io/badge/TLS-yes%20(self--signed)-orange)
![money](https://img.shields.io/badge/extra%20cost-%240-brightgreen)
![mood](https://img.shields.io/badge/mood-homicidal-red)

You know what pisses me off? People who **SSH into prod and "just fix one thing."**
One load balancer. Two web nodes. One database that no bot on Earth can touch.
**One command.** Because your hands are not a deployment tool, Kevin.

```
make env  →  put the IP in inventory/hosts.ini  →  make deploy  →  logins print on screen
```

---

## 🧠 The whole thing in one picture

```
                  THE INTERNET (9 billion bots + your ex)
                              │
                         80 / 443 only
                              ▼
                     ┌─────────────────┐
                     │  lb  (nginx)    │  ← the ONLY hole that's open. Choose wisely.
                     │  TLS · random   │
                     └───┬─────────┬───┘
              random ┌───┘         └───┐ random          /phpmyadmin/
                     ▼                 ▼                       │
              ┌────────────┐    ┌────────────┐                 ▼
              │ web-1      │    │ web-2      │           ┌────────────┐
              │ nginx+php  │    │ nginx+php  │           │ phpMyAdmin │
              └─────┬──────┘    └─────┬──────┘           └─────┬──────┘
                    │  shared folder  │                        │
                    └───────┬─────────┴────────────────────────┘
                            ▼
                     ┌─────────────┐
                     │  MariaDB    │  ← no port, no route out, no visitors. A monk.
                     └─────────────┘
```

![thinking](./ressource/memes/thinking-other-women.jpg)

```mermaid
flowchart LR
    V([Visitor]) -->|80 / 443| LB[lb · nginx]
    LB -->|random| W1[web-1]
    LB -->|random| W2[web-2]
    LB -->|/phpmyadmin/| PMA[phpMyAdmin]
    W1 --> DB[(MariaDB)]
    W2 --> DB
    PMA --> DB
    classDef open fill:#d6f5d6,stroke:#2d8a2d;
    classDef closed fill:#fde2e2,stroke:#b33;
    class LB open;
    class W1,W2,PMA,DB closed;
```

🟢 public: `lb` &nbsp; 🔴 private: everything else. Like your browser history.

![distracted](./ressource/memes/distracted-boyfriend.jpg)

---

## 🚀 Deploy (3 steps, one brain cell required)

direnv loads the Nix shell in this directory (Python, Ansible 2.16–2.18, yamllint). Once per clone:

```sh
direnv allow
```

```sh
make env        # readable random logins → .env (never in git)
make setup      # makes inventory/hosts.ini
# edit it:      cloud1-1 ansible_host=<IP> ansible_user=root
make deploy     # go touch grass for 5 minutes
```

![waiting](./ressource/memes/waiting-skeleton.jpg)

At the end it **hands you the passwords**, because remembering them was never your strong suit:

```
Server <IP>
  site         https://<IP>/
  wp-admin     https://<IP>/wp-admin/
  phpMyAdmin   https://<IP>/phpmyadmin/

SERVICE                USER                   PASSWORD
WordPress admin        clever_seal            Maple-Harbor-Island-67
WordPress author       brave_otter            Cedar-Ocean-Lemon-42
phpMyAdmin / MariaDB   db_koala               River-Amber-Coral-18
MariaDB root           root                   Forest-Daisy-Pebble-73
```

*(fake, relax. yours are random, saved in gitignored `credentials.txt`. `make creds FORMAT=json` for the nerds.)*

### 🔒 Your secrets never live in the repo (so a wipe can't nuke them)

```
 ~/.config/cloud-1/            ← survives logout, /goinfre wipes, fresh clones
   ├── .env                    passwords
   ├── hosts.ini               server IP
   ├── credentials.txt         from make creds / make deploy
   └── backups/                local copies from make backup (never ./backups)

 <repo>/.env             ──symlink──►  ~/.config/cloud-1/.env
 <repo>/inventory/hosts.ini ─symlink─►  ~/.config/cloud-1/hosts.ini
```

```sh
git clone … && cd Cloud-1 && make     # any make command relinks them. Nothing to redo.
CLOUD1_CONFIG=/some/folder make …     # use another folder
```

Existing real files are copied there once, never overwritten.

`make backup` copies a dump into `~/.config/cloud-1/backups`, or `$CLOUD1_CONFIG/backups` if you moved the folder. The server keeps its own dumps in `/srv/cloud-1/backups`. There is no `./backups`.

### Passwords: ❌ Trash vs ✅ God-Tier

```diff
- MYSQL_PASSWORD=admin123
- WP_ADMIN_USER=admin
+ MYSQL_PASSWORD=River-Amber-Coral-18
+ WP_ADMIN_USER=clever_seal
```

![kermit](./ressource/memes/evil-kermit.jpg)

![pawn](./ressource/memes/pawn-stars.jpg)

---

## 🎮 Every command

```
make env            random logins
make deploy         install + show logins
make creds          show logins again
make check          is it alive?
make demo           prove it to the evaluator
make deploy N=4     more nodes (bigger is better, ladies)
make backup         server /srv/cloud-1/backups → ~/.config/cloud-1/backups
make restore FILE=  that local copy (or $CLOUD1_CONFIG/backups/…)
make local / down   test in a VirtualBox VM
```

![brain](./ressource/memes/expanding-brain.jpg)

---

## ✅ Correction steps (the defense, speedrun)

![cinema](./ressource/memes/absolute-cinema.jpg)

Tick the box. Show the result. Say the line. Don't f*ck it up.

```
[ ] 1  Front       https://<IP>/                  footer: "Served by web-N (<IP>)"
[ ] 2  Infra       make demo                      web-1 AND web-2 answer
[ ] 3  CDN         view-source → "jsdelivr"       CSS comes from a CDN
[ ] 4  Sessions    log in, refresh 10x            never kicked out
[ ] 5  Sync        post + image                   shows on both nodes
[ ] 6  Schema      the picture above              explain it
[ ] 7  Scale       make deploy N=4 → N=2          more nodes, then back
[ ] 8  HA          docker kill cloud1-web-1       site lives, node returns
[ ] 9  HA 2        docker stop cloud1-mariadb     down, then back, data intact
[ ] 10 Security    nmap -Pn <IP>                  only 22 / 80 / 443
[ ] 11 Cost        one small server               $0 extra
```

### 1 · Front

```
 https://<IP>/        (self-signed cert: "Advanced → Proceed". Yes, it's fine, grow up.)

   ┌──────────────────────────────────────┐
   │  Hello world!                        │
   │      Served by web-2 (203.0.113.7)   │   ← changes on refresh
   └──────────────────────────────────────┘
 one node on purpose:  /_node/web-1/   /_node/web-2/
```

![harold](./ressource/memes/hide-pain-harold.jpg)

### 2 · Two servers, random, separate DB

```sh
for i in $(seq 20); do curl -ksI https://<IP>/ | grep -i x-served-by; done
```

```
x-served-by: web-1
x-served-by: web-2      ← mixed = random = ✅
x-served-by: web-2
x-served-by: web-1
```

`docker ps` → `cloud1-mariadb` is its own container with **no published port**. Untouchable. Like a Kardashian.

### 3 · CDN

```html
<link rel='stylesheet' href='https://cdn.jsdelivr.net/npm/normalize.css@8.0.1/normalize.css'>
```

![doge](./ressource/memes/buff-doge-cheems.jpg)

![fry](./ressource/memes/futurama-fry.jpg)

> **"Why a CDN?"** Files come from a server next to the visitor. Faster for them, less load for us. Your single server is not a pack mule.

### 4 · Sessions

```
log in on /wp-admin/ → refresh 10x
node:  web-1 web-2 web-2 web-1 web-1 ...   still logged in ✅
why:   same database + same wp-config.php (same salts)
```

### 5 · Sync

```
upload image on node A ─┐
                        ├─► same wp-content folder + same DB ─► visible on node B
publish post on node A ─┘
```

### 6 · Scale

```
make deploy N=4    web-3, web-4 start · lb rewrites itself · site never blinks
make deploy N=2    back to normal. Shrinkage is natural, relax.
```

> ⚠️ **Honest bit:** on demand, not auto-on-traffic. A real autoscaler needs more machines = more money. We're running on a client's credit and a prayer.

### 7 · HA: kill things on purpose

```sh
docker kill cloud1-web-1        # murder
# site: still up (lb steps over the corpse)
# ~1 min: web-1 is back  (restart: always + health timer)
docker kill cloud1-web-1 cloud1-web-2   # double homicide
# health timer revives both. Necromancy, but legal.
```

![batman](./ressource/memes/batman-slap.jpg)

```
timer (every minute) ──► cloud1-health ──► stopped?  ──► docker start ──► reload lb
                                      └──► down/up?  ──► journal + optional e-mail
```

Alerts: `journalctl -u cloud1-health` always. E-mail only if `ALERT_EMAIL` + `SMTP_*` are in `.env`.

### 8 · DB dies

```
 Container crashes   → Docker restarts it            → nothing lost
 Data lost           → make restore FILE=~/.config/cloud-1/backups/…   → lose < 24 h (nightly 03:15 in /srv/cloud-1/backups)
 Whole machine dies  → ❌ not covered (one server). Pray. Or pay.
```

```sh
docker stop cloud1-mariadb    # site: DB error page
docker start cloud1-mariadb   # site: back, posts intact
```

![drowning](./ressource/memes/mother-drowning.jpg)

![flex](./ressource/memes/flex-tape.jpg)

### 9 · Security

```
 internet ─► 22   SSH    key only (+ optional IP allowlist)
          ─► 80   HTTP   → bounced to HTTPS
          ─► 443  HTTPS  TLS 1.2+
          ─✗ 3306, 9000, everything else     BLOCKED. Closed. Not tonight, Josephine.
 DB: only reachable from web-N + phpMyAdmin, on an internal Docker network
```

![soldier](./ressource/memes/soldier-child.jpg)

### ❌ Trash vs ✅ God-Tier

```
❌ ports: ["3306:3306"]            ✅ no ports at all (internal network)
❌ passwords in git                ✅ .env is gitignored, scanned by secrets-check
❌ SSH open to the planet          ✅ cloud1_ssh_allowed_cidrs
❌ one giant container             ✅ 1 process = 1 container
```

![hackerman](./ressource/memes/roll-safe.jpg)

### 10 · Cost

```
 1 Droplet · 0 managed LB · 0 extra servers · 0 domains bought · self-signed cert
 < 2 GB RAM? a 2 GB swap file is added automatically
```

![reaper](./ressource/memes/grim-reaper.jpg)

---

## 📜 The subject, in ticks

```
✅ Fully automated (Ansible)           make deploy
✅ Reboot-proof                        restart: always · data in /srv/cloud-1/data
✅ Several servers in parallel        extra lines in the inventory. Ansible runs those hosts in parallel. Each host is a full stack.
✅ Only needs SSH + Python             Ubuntu 20.04-like is enough
✅ 1 process = 1 container             official images only
✅ DB not reachable from internet      no published port; make check fails otherwise
✅ docker-compose.yml                  repo root
✅ TLS                                 self-signed or Let's Encrypt
✅ URL-based routing                   / → WordPress · /phpmyadmin/ → phpMyAdmin
```

![boromir](./ressource/memes/one-does-not-simply.jpg)

---

## 🔄 Reboot test

```sh
ssh root@<IP> reboot      # wait ~1 min
make check                # all OK
# log in: posts + images still there
```

![bike](./ressource/memes/bike-fall.jpg)

---

## 🛡️ Evaluator questions

```
Why Ansible?                 No agent, idempotent
Container vs VM?             Shares the kernel, lighter
Why a shared folder?         Upload once, seen everywhere
Session survives?            Same salts + one DB
Changed a password, broke?   DB keeps its first one
```

![monkey](./ressource/memes/monkey-puppet.jpg)

> ⚠️ **Honest limit.** Subject "several servers" means extra lines in the inventory. Ansible runs those hosts in parallel, and each host is a full stack — own load balancer, own web nodes, own database. Not a shared cluster, Kevin. The two web nodes are containers on one machine, so a refresh can show a different server id and the same posts. If that machine dies, the site dies. The client isn't paying for a second box.

![trophy](./ressource/memes/trophy.jpg)

![change](./ressource/memes/change-my-mind.jpg)

---

## 📋 What the evaluator runs

Ten Yes/No boxes on the [scale](https://www.42evalhub.com/data/specs/cloud-1.html). First No stops the defense.

```
1  WordPress      Site is WordPress. Refresh keeps the posts. Footer server id may change.
2  Ports          From outside, 80 and 443 answer and the database does not. Port 22 stays open because the subject requires SSH.
3  Second host    make deploy on a second machine. Same site.
4  Idempotent     make deploy again. Still works.
5  Roles          roles/web and roles/db are separate.
6  Secrets        No passwords in git.
7  Images         nginx:1.27-alpine, config copied last. WordPress, MariaDB, phpMyAdmin: official images.
8  Containers     lb, nginx, php-fpm, MariaDB, and phpMyAdmin are separate containers on Docker networks.
9  Volumes        WordPress and MariaDB are bind mounts under /srv/cloud-1/data. docker inspect shows them. docker volume ls lists named volumes, not these mounts.
10 Up / restart   docker compose up starts all. docker compose restart <service> restarts one.
```

---

## 🧰 Rules the playbook enforces (so you can't be a moron)

```diff
- empty password                       → refused
- WordPress user called "admin"        → refused
- password == login (on a public IP)   → refused
- password < 8 chars (public IP)       → refused
- quotes, $, \, spaces, {{ in values   → refused
```

![mocking](./ressource/memes/mocking-spongebob.jpg)

---

## 📁 Where stuff lives

```
playbook.yml                 common → docker → firewall → app
roles/app/templates/         compose · nginx lb · nginx node · health · backup
roles/app/files/             cloud1-node.php  (footer + CDN stylesheet)
docker-compose.yml           readable copy of the template   (make compose)
scripts/                     gen-env · show-creds · demo · eval-check
```

![aliens](./ressource/memes/ancient-aliens.jpg)

---

## 🧹 After the defense

```
DELETE THE SERVER.  A forgotten server = a surprise bill. Don't get f*cked by DigitalOcean.
```
