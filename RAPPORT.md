# RAPPORT — what changed in Cloud-1, and why

> Written for **AI coding agents (Cursor, GitHub agents) and reviewers**. Read this first. It lists every change, the reason for it, the files it touches, how it was tested, and what is deliberately NOT done.
> Branch: `code-review`, rebased on `cursor/fix-code-review-issues-91f2`. Nothing here is pushed.

## 0. TL;DR

| Before | After |
| --- | --- |
| 1 stack per server: nginx + wordpress + phpmyadmin + mariadb | **Load balancer + N web nodes (default 2) + 1 DB + phpMyAdmin** on one host |
| README said the extra `correction.pdf` items are "older scale" | The correction items are implemented and documented (README "Correction steps") |
| `make deploy` printed nothing useful | `make deploy` prints a **logins table**, writes `credentials.txt` |
| No ops tooling | health timer, nightly backup, `make backup/restore/demo/check` |
| Passwords chosen by hand | `make env` writes readable random ones (`scripts/gen-env.sh`) |

Why: the school grading sheet (`ressource/correction.pdf`) asks for 2 servers behind random redirection, a separate DB, a CDN stylesheet, shared sessions, synchronized uploads, scalability, HA, security, cost. The client's single Droplet is the only machine (no extra money), so "servers" are **containers (web nodes) on that one host**. This limit is stated in the README on purpose.

## 1. Architecture (source of truth: `roles/stack/templates/docker-compose.yml.j2`)

```
Internet ─80/443─► lb (nginx) ──random──► web-1 (nginx) ─► web-1-wp (php-fpm) ┐
                      │       └─random──► web-2 (nginx) ─► web-2-wp (php-fpm) ├─► mariadb   (network "data", internal)
                      └─/phpmyadmin/───► phpmyadmin ───────────────────────────┘
  shared host dir /srv/cloud-1/data/wordpress is mounted in every web-N-wp and web-N (uploads, plugins, wp-config.php)
```

- Only `lb` publishes ports (80, 443). `verify.yml` fails the deploy if any other container publishes a host port.
- `data` network is `internal: true`: the DB has no route to the internet.
- Same `wp-config.php` (same auth salts) + same DB ⇒ an admin cookie is valid on every node. Same `wp-content` ⇒ an upload on one node exists on all.
- Node identity: nginx sets `fastcgi_param CLOUD1_NODE web-N` and header `X-Served-By`; the mu-plugin `roles/web/files/cloud1-node.php` prints "Served by web-N (IP)" in the footer and enqueues `normalize.css` from `cdn.jsdelivr.net` (the CDN item).
- `/_node/web-N/` on the lb reaches a single node (to show each node on its own).

## 2. Change log by file

### Playbook and variables
| File | Change | Why |
| --- | --- | --- |
| `playbook.yml` | New pre-tasks: node count must be int in 2..6; every `.env` key required; reject `'`, `"`, `$`, `\`, spaces, `{{`/`}}` in values; password strength on public IPs | A bad `.env` value breaks Compose / shell / Jinja in confusing ways. Fail early with a clear message |
| `group_vars/all/vars.yml` | `.env` parser trims whitespace/CRLF and strips one pair of quotes; new vars `cloud1_web_nodes` (2), `cloud1_backup_dir`, `cloud1_alert_email`, `cloud1_smtp_*` | Trailing spaces used to end up inside passwords |
| `roles/stack/templates/env.j2` | Compose env file, values single-quoted | Compose does not expand `$` in single quotes. (Validation guarantees no `'` in values) |

Pitfall fixed during testing: passing `-e cloud1_web_nodes=2` gives the **string** `"2"`; the assert `cloud1_web_nodes | int == cloud1_web_nodes` failed. The Makefile now passes JSON: `-e '{"cloud1_web_nodes": 2}'`. Keep it that way.
Pitfall 2: a regex with `"`, `$` inside a Jinja string broke templating. The pattern in `playbook.yml` uses `\x27 \x22 \x24 \x5c \x7b \x7d` escapes. Do not "simplify" it back.

### Role `app`
| File | Change | Why |
| --- | --- | --- |
| `templates/docker-compose.yml.j2` (new) | Generates `lb`, `web-N`, `web-N-wp` (loop over `cloud1_web_nodes`), `mariadb`, `phpmyadmin`; healthchecks; `restart: always`; networks `public`, `web`, `data` | One template ⇒ N nodes. Replaces the single-stack `app/docker-compose.yml` |
| `templates/nginx-lb.conf.j2` (new) | `upstream` with `random`, `max_fails=2 fail_timeout=10s`; HTTP→HTTPS; ACME path; TLS; `/phpmyadmin/`; `/_node/web-N/`; `/_health` | Random redirection + dead-node skipping |
| `templates/nginx-node.conf.j2` (new) | Per node: PHP via `web-N-wp:9000`, `X-Served-By`, static cache | Node identity + 1 process per container |
| `templates/nginx.conf.j2` (deleted) | Old single-stack nginx config, no longer referenced | Dead code |
| `files/cloud1-node.php` (new) | mu-plugin: footer "Served by", CDN `normalize.css` | Correction: server IP on page; CSS from a CDN |
| `tasks/main.yml` | Renders compose from the template; per-node config dirs; removes config of deleted nodes; restarts nodes whose config changed; reloads lb; includes `node-plugin.yml`, `ops.yml` | Supports scaling both ways (`make deploy N=…`) |
| `tasks/node-plugin.yml` (new) | Copies the mu-plugin into `wp-content/mu-plugins` | Cannot be disabled from the admin |
| `tasks/ops.yml` (new) | Installs `/usr/local/sbin/cloud1-{health,backup,restore}`, systemd timers (health every minute, backup nightly 03:15), `/etc/cloud1/health.env` (0600, `no_log`) | HA, DB-failure and alert items |
| `tasks/tls.yml` | Self-signed cert is **regenerated when the name (IP/domain) changes**; marker file `self-signed.san`; Let's Encrypt certs never replaced | Old `creates:` kept a stale cert after an IP change |
| `tasks/letsencrypt.yml` | Targets the `lb` container | nginx moved |
| `tasks/verify.yml` | Each node answers and reports its own `X-Served-By`; 40 requests through lb must hit >1 node; only `lb` may publish ports; DB not on host | The correction's checks run on every deploy |
| `templates/cloud1-health.py.j2` (new) | Starts stopped containers, reloads lb, checks HTTPS, logs state changes, optional SMTP e-mail | "A crashed node comes back"; admin alert |
| `templates/cloud1-backup.sh.j2`, `cloud1-restore.sh.j2` (new) | `mariadb-dump` to `/srv/cloud-1/backups` (keep 7), restore from a dump | DB-failure answer (< 24 h loss) |

### Role `common`
| File | Change | Why |
| --- | --- | --- |
| `roles/common/tasks/main.yml` | Reads RAM from `/proc/meminfo`; on < 3 GB creates a 2 GB `/swapfile` + fstab line | ~7 containers need ~2 GB. `gather_subset` excludes hardware facts, so `ansible_memtotal_mb` is NOT available — that is why `/proc/meminfo` is read |

### Repo root and scripts
| File | Change | Why |
| --- | --- | --- |
| `docker-compose.yml` | Real file now (was a symlink to `app/docker-compose.yml`), **generated** from the template by `scripts/render-compose.py` | Subject requires a `docker-compose.yml`. `make compose` regenerates it; editing it by hand is wrong |
| `app/` | Deleted | Duplicate of the template |
| `Makefile` | Rewritten. `make` = help. Targets: `env deploy creds check demo backup restore local down` (+ `setup`, `link`, `compose` for internal and developer use; scale = `make deploy N=…`) | Friendly UX. `deploy` ends with the logins table |
| `scripts/gen-env.sh` (new) | Readable random usernames (`clever_seal`) and passwords (`Maple-Harbor-Island-67`); refuses to overwrite a used `.env` without `--force`; adds `ALERT_EMAIL`/`SMTP_*` | Study project, readable credentials |
| `scripts/show-creds.sh` (new) | Table or `--json`; writes `credentials.txt` (0600) | "Show users and credentials after deploy" |
| `scripts/demo.sh` (new) | 20 requests balance; CDN link; admin session over 10 LB requests; upload via LB then fetch from each node path; port scan | Evaluator demo (`make demo`) |
| `scripts/eval-check.sh` | Rewritten for lb/web-N containers; balancing check; no DB port | Old one looked for `cloud1-nginx` etc. |
| `scripts/render-compose.py` (new) | Renders/checks `docker-compose.yml` from the template | Keep the readable file in sync |
| `scripts/fetch-memes.sh`, `scripts/make-memes.py` (new) | Download blank templates to `ressource/memes/templates/`, then write the captions INTO the images (`ressource/memes/*.jpg`, what the README links) | Memes are committed; these are the fallback / the way to edit captions |
| `.env.example`, `.gitignore` | New optional keys; ignore `credentials.txt`, `backups/` | No secrets in git |
| `README.md` | Rewritten: visual, R-rated roast tone, 24 captioned memes, "Correction steps" | User request: less text, more visuals, harder humor. The technical content (commands, steps, limits) is accurate and must stay accurate when editing jokes |
| `ressource/` | Holds memes (`ressource/memes/`, captions drawn into the images; templates in `ressource/memes/templates/`) and the two PDFs (`Cloud-1.subject.pdf`, `correction.pdf`) | Root was bloated. PDFs are git-excluded locally (`.git/info/exclude`); `Cloud-1.subject.pdf` was tracked, so git shows it deleted at the old path |
| `RAPPORT.md` | This file | Agent-readable change log |

### Persistent private files (added after a data-loss incident)

Problem: `.env` (passwords) and `inventory/hosts.ini` (server IP) are gitignored. The checkout lives in `/goinfre`, which is wiped at logout, so a fresh clone got the placeholder example files back: `make deploy` failed with "Put your server IP in inventory/hosts.ini first", and the generated passwords were lost (the DB on the server still held them).

| File | Change |
| --- | --- |
| `scripts/link-config.sh` (new) | Stores the real files in `~/.config/cloud-1/` (`CLOUD1_CONFIG` overrides) and symlinks `.env` and `inventory/hosts.ini` to them. Copies an existing real file there first, never overwrites, keeps a `.bak` of anything in the way |
| `Makefile` | New `link` target (part of `setup` and `env`); at parse time it relinks when `inventory/hosts.ini` is missing, because `HOST` is read from it before any target runs. `make backup` saves to `~/.config/cloud-1/backups` |
| `scripts/show-creds.sh` | `credentials.txt` is written to `~/.config/cloud-1/` instead of the repo |
| `.gitignore` | ignores `inventory/*.bak` |

Rule for agents: never write secrets or the server IP into tracked files; they belong in `~/.config/cloud-1/`. Verified by copying the repo without those files and running `make creds`: both symlinks were recreated.

### Changes made by the Cursor agent after this report was written (already on `main`)

- `Makefile`: `KEYFILE`/`SCP` variables so ssh/scp use `ansible_ssh_private_key_file` from the inventory; `make restore` uploads to a `mktemp` file in `/srv/cloud-1/backups` (mode 700) and removes it after the restore.
- `.ansible-lint`, `.yamllint` added; small fixes in `playbook.yml`, `tls.yml`, `verify.yml`, `scripts/demo.sh`, `scripts/eval-check.sh`, `scripts/local-vm.sh`.
- The README was replaced by a shorter "defense in order of the scale" version and this file and the memes were removed; this branch restores them.

## 3. How it was tested (real runs, not only syntax)

Clean Ubuntu 20.04 VM (VirtualBox, `make local`):

| Test | Result |
| --- | --- |
| Full playbook | `ok=76 failed=0` |
| Re-run (idempotency) | `changed=0` |
| `scripts/eval-check.sh` | all OK |
| `scripts/demo.sh` | 11/11 pass (both nodes, CDN, session across nodes, upload visible on both, only 80/443 open, 3306/9000/8080 closed) |
| `docker kill cloud1-web-1` | site stays 200; health timer restores it |
| Kill both nodes | 504 for a moment; health timer restarts both; 200 |
| DB stop / start | 500 while down; 200 after; data intact |
| Backup then restore | OK |
| Scale 2 → 4 → 2 | OK both ways; extra containers and config removed |
| Reboot VM | site 200 after boot, `eval-check passed`, demo 11/11 |

Static: `ansible-playbook --syntax-check`, `scripts/render-compose.py --check`, `scripts/secrets-check.sh`.

**Not yet tested on the client Droplet.** First real deploy there is `make deploy`; it upgrades in place (old `cloud1-nginx`/`cloud1-wordpress` are replaced by `cloud1-lb`/`cloud1-web-N`, data in `/srv/cloud-1/data` is kept, `.env` passwords unchanged).

## 4. Security posture (what is secured, and where it is enforced)

Read this before changing anything that touches ports, secrets or the database. Each row names the file that enforces it and the check that proves it.

| Area | Control | Enforced / proven by |
| --- | --- | --- |
| Public ports | Only 22, 80, 443 reachable. UFW default deny incoming | `roles/firewall` (UFW), `scripts/demo.sh` port scan |
| Docker bypasses UFW | `DOCKER-USER` filter rebuilt in a fixed order; Docker start is never blocked | `roles/firewall` (colleague branch, kept) |
| Published ports | Only `lb` publishes 80/443. Any other container with a host port fails the deploy | `roles/web/tasks/verify.yml`, `scripts/eval-check.sh` |
| Database | No host port; `data` network is `internal: true` (no route out); reachable only from web nodes and phpMyAdmin | `docker-compose.yml.j2`, `verify.yml` (`:3306` not in `ss -tlnp`) |
| SSH | Key login. Optional allowlist `cloud1_ssh_allowed_cidrs` (IPv4/IPv6) | `roles/firewall` |
| Secrets in git | `.env`, `inventory/hosts.ini`, `credentials.txt`, keys, certs are gitignored and live in `~/.config/cloud-1/` | `.gitignore`, `scripts/link-config.sh`, `scripts/secrets-check.sh` |
| Secrets on the server | Compose `.env` mode 0600, `no_log` on tasks that carry passwords, alert settings in `/etc/cloud1/health.env` mode 0600, TLS private key 0600 | `roles/stack/tasks/main.yml`, `roles/web/tasks/ops.yml`, `roles/web/tasks/tls.yml` |
| Input validation | Required keys present; no quotes, `$`, `\`, spaces or `{{ }}` in `.env` values; no WordPress user containing `admin`; on a public IP passwords are 8+ chars and differ from the login | `playbook.yml` pre_tasks |
| Transport | HTTP redirects to HTTPS; TLS 1.2+; self-signed by default, Let's Encrypt with a domain; cert regenerated when the name changes | `nginx-lb.conf.j2`, `tls.yml` |
| HTTP hardening | `server_tokens off`, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`; dotfiles denied before the PHP location | `nginx-lb.conf.j2`, `nginx-node.conf.j2` |
| Alert e-mail | SMTP STARTTLS verifies the server certificate (`ssl.create_default_context()`); fixes the Cursor security finding on PR #2 | `cloud1-health.py.j2` |
| Images | WordPress, MariaDB, and phpMyAdmin are pinned Hub images. The nginx load balancer and nginx node are thin images `FROM nginx:1.27-alpine` | `docker-compose.yml.j2`, `docker/nginx-lb/Dockerfile`, `docker/nginx-node/Dockerfile` |

Not covered on purpose: machine-level failure (single Droplet), automatic scaling on traffic, a trusted CA certificate without a domain. See section 5.

## 5. Known limits (do not "fix" without asking)

- "Several servers" = web nodes on **one** machine (no extra cost). A machine-level failure is not covered.
- Scaling is **on demand** (`make deploy N=…`), not automatic on traffic. A real autoscaler needs more machines (money).
- TLS is self-signed by default (no domain). Let's Encrypt works with `cloud1_domain` + `cloud1_tls_mode: letsencrypt`.
- Passwords cannot change after the first deploy (the DB keeps the first one).
- The real server IP is not in the repo (public repo). It lives in the gitignored `inventory/hosts.ini`.

## 6. Rules for agents editing this repo

1. Never commit `.env`, `inventory/hosts.ini`, `credentials.txt`, `backups/`, keys. Run `./scripts/secrets-check.sh`.
2. Edit `roles/stack/templates/docker-compose.yml.j2`, then run `make compose`. Check with `python3 scripts/render-compose.py --check`.
3. Pass `cloud1_web_nodes` as an **integer** (`-e '{"cloud1_web_nodes": 3}'`).
4. Keep 1 process = 1 container and no published port except `lb` 80/443.
5. After any change to roles: `ansible-playbook --syntax-check -i inventory/hosts.ini playbook.yml`, then `make local` (needs ~6 GB in `/goinfre`) and `make demo`.
6. Commit messages: follow section 6.

## 6b. Branch audit (all remote branches compared with `main`)

`main` is a squash merge of PR #2, so ahead/behind counts of older branches are misleading. Each branch was compared file by file.

| Branch | Unique content | Decision |
|---|---|---|
| `cursor/fix-code-review-issues-91f2` | SSH CIDR allowlist, stale-rule drop, IPv6 handling | Already in `main`, identical |
| `cursor/bc-440081bd-…-5a4a` | Competing stale-CIDR logic (reads `/etc/ufw/user.rules`); old single-nginx `verify.yml` | Superseded. `main` keeps the 91f2 variant and the load-balancer-aware `verify.yml` (checks `:::` and `[::]:` publishers) |
| `learning` | Autosync files only (`.cavemanrc`, `CLAUDE.md`, `.codegraph`, PDFs) | Not submission files, skipped |
| `cursor/cloud-1-ansible-deploy-7ffe` | Original single-server layout (`app/docker-compose.yml`, `site.yml`, `init-secrets.sh`) | Superseded by the load-balancer layout |
| `backup/pre-cleanup-20261212` | Older full copy of this work | `main` has a newer version of every file; README, RAPPORT and memes come from `restore-readme` |
| `restore-readme` | Visual README, this file, memes, meme scripts | Merged into the combined branch |

No code was ported from the superseded branches. Rule for agents: do not re-add `Cloud-1.subject.pdf`, `correction.pdf`, `.cavemanrc`, `CLAUDE.md` or `.codegraph/` to tracked files.

## 7. Commit history (read `git log` for the full messages)

Every commit message states what changed, why, how it was verified, and the security impact. Order:

1. `feat(ops)` health timer, nightly DB backup, restore, swap, verified SMTP STARTTLS
2. `feat(app)` serving-node footer and CDN stylesheet (mu-plugin)
3. `fix(deploy)` `.env` parsing and validation, self-signed cert regeneration
4. `feat(app)` load balancer + N web nodes + shared database
5. `feat(dx)` Makefile, `.env` generator, logins table, demo and checks
6. `fix(dx)` secrets and server IP kept outside the repo (`~/.config/cloud-1`)
7. `docs` README, RAPPORT.md, `ressource/`

When you add a commit: say what, why, how it was verified, and any security impact. Never add co-author or "generated with" trailers.
