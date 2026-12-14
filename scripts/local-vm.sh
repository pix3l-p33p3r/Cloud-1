#!/usr/bin/env bash
# Local test only: create Ubuntu 20.04 VirtualBox VMs, then deploy to them with
# the same playbook used for cloud servers. No sudo needed.
#   scripts/local-vm.sh up [count]   create/start VMs and deploy
#   scripts/local-vm.sh down         delete the VMs
# Image and VM disks go to CLOUD1_CACHE (needs about 6 GB per VM). The default is
# /goinfre (42 workstations), else /var/tmp. Not $HOME: the quota is too small.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -d "/goinfre/$(id -un)" ]]; then
  DEFAULT_CACHE="/goinfre/$(id -un)/cloud-1-vm"
else
  DEFAULT_CACHE="/var/tmp/cloud-1-$(id -un)"
fi
CACHE="${CLOUD1_CACHE:-$DEFAULT_CACHE}"
IMAGE_URL=https://cloud-images.ubuntu.com/focal/current
OVA=focal-server-cloudimg-amd64.ova
KEY="$CACHE/id_ed25519"
INVENTORY="$ROOT/inventory/local.ini"
PREFIX=cloud1-local
NET=192.168.56 # VirtualBox default host-only range
SSH_OPTS=(-i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes -o ConnectTimeout=5)

vm_names() {
  VBoxManage list vms | sed -n "s/^\"\($PREFIX-[0-9]*\)\".*/\1/p"
}

# Print the host-only interface for $NET, creating it if needed.
hostonly_if() {
  local name
  name="$(VBoxManage list hostonlyifs |
    awk -v ip="$NET.1" '/^Name:/ {n = $2} /^IPAddress:/ && $2 == ip {print n}')"
  if [[ -z "$name" ]]; then
    name="$(VBoxManage hostonlyif create 2>/dev/null | sed -n "s/^Interface '\(.*\)' was.*/\1/p")"
    VBoxManage hostonlyif ipconfig "$name" --ip "$NET.1" --netmask 255.255.255.0
  fi
  echo "$name"
}

fetch_image() {
  [[ -f "$CACHE/$OVA" ]] && return
  echo "Downloading Ubuntu 20.04 cloud image (about 600 MB, once)..."
  curl -fL --progress-bar -o "$CACHE/$OVA.part" "$IMAGE_URL/$OVA"
  local sum
  sum="$(curl -fsS "$IMAGE_URL/SHA256SUMS" | awk -v f="*$OVA" '$2 == f {print $1}')"
  echo "$sum  $CACHE/$OVA.part" | sha256sum --check --quiet
  mv "$CACHE/$OVA.part" "$CACHE/$OVA"
}

# cloud-init seed: root SSH key and a fixed host-only address.
create_vm() {
  local i="$1" name="$PREFIX-$1" ip="$NET.$((9 + $1))" iface="$2"
  local dir="$CACHE/$name" mac1 mac2
  mac1="$(printf '080027C101%02X' "$i")"
  mac2="$(printf '080027C102%02X' "$i")"
  colons() { echo "$1" | sed 's/../&:/g; s/:$//' | tr 'A-F' 'a-f'; }

  mkdir -p "$dir"
  cat >"$dir/user-data" <<EOF
#cloud-config
disable_root: false
users:
  - name: root
    ssh_authorized_keys:
      - $(cat "$KEY.pub")
EOF
  printf 'instance-id: %s\nlocal-hostname: %s\n' "$name" "$name" >"$dir/meta-data"
  cat >"$dir/network-config" <<EOF
version: 2
ethernets:
  nat:
    match: {macaddress: "$(colons "$mac1")"}
    dhcp4: true
  hostonly:
    match: {macaddress: "$(colons "$mac2")"}
    addresses: [$ip/24]
EOF
  (cd "$dir" && xorriso -as mkisofs -quiet -output seed.iso -volid cidata -joliet -rock \
    user-data meta-data network-config)

  local free_kb
  free_kb="$(df -Pk "$CACHE" | awk 'NR == 2 {print $4}')"
  if ((free_kb < 5500000)); then
    echo "less than 5.5 GB free in $CACHE; free space or set CLOUD1_CACHE to a bigger disk" >&2
    exit 1
  fi

  echo "Creating VM $name ($ip)..."
  VBoxManage import "$CACHE/$OVA" --vsys 0 --vmname "$name" --cpus 2 --memory 2048 \
    --basefolder "$CACHE/vms" >/dev/null
  VBoxManage modifyvm "$name" \
    --nic1 nat --macaddress1 "$mac1" \
    --nic2 hostonly --hostonlyadapter2 "$iface" --macaddress2 "$mac2" \
    --uart1 0x3F8 4 --uartmode1 file "$dir/console.log"
  VBoxManage storagectl "$name" --name seed --add sata --portcount 1
  VBoxManage storageattach "$name" --storagectl seed --port 0 --device 0 \
    --type dvddrive --medium "$dir/seed.iso"
}

wait_for_ssh() {
  local ip="$1"
  echo "Waiting for SSH on $ip..."
  for _ in $(seq 60); do
    if ssh "${SSH_OPTS[@]}" "root@$ip" true 2>/dev/null; then
      # First boot still holds the apt lock until cloud-init ends.
      ssh "${SSH_OPTS[@]}" "root@$ip" 'cloud-init status --wait >/dev/null' || true
      return
    fi
    sleep 5
  done
  echo "no SSH on $ip; see $CACHE/*/console.log" >&2
  exit 1
}

up() {
  local count="${1:-1}" iface i ip
  mkdir -p "$CACHE"
  chmod 700 "$CACHE"
  # /var/tmp is shared: refuse a directory that another user created.
  [[ -O "$CACHE" ]] || { echo "$CACHE is not owned by you" >&2; exit 1; }
  [[ -f "$KEY" ]] || ssh-keygen -q -t ed25519 -N '' -f "$KEY"
  fetch_image
  iface="$(hostonly_if)"

  printf '[cloud1]\n' >"$INVENTORY"
  for i in $(seq "$count"); do
    vm_names | grep -qx "$PREFIX-$i" || create_vm "$i" "$iface"
    VBoxManage list runningvms | grep -q "\"$PREFIX-$i\"" ||
      VBoxManage startvm "$PREFIX-$i" --type headless >/dev/null
    printf '%s-%s ansible_host=%s.%s\n' "$PREFIX" "$i" "$NET" "$((9 + i))" >>"$INVENTORY"
  done
  cat >>"$INVENTORY" <<EOF

[cloud1:vars]
ansible_user=root
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_private_key_file=$KEY
ansible_ssh_common_args='-o IdentitiesOnly=yes -o UserKnownHostsFile=/dev/null'
EOF
  for i in $(seq "$count"); do
    wait_for_ssh "$NET.$((9 + i))"
  done

  cd "$ROOT"
  if [[ -n "${VIRTUAL_ENV:-}" && -x "$VIRTUAL_ENV/bin/ansible-playbook" ]]; then
    ansible_playbook="$VIRTUAL_ENV/bin/ansible-playbook"
  else
    ansible_playbook="$ROOT/.venv/bin/ansible-playbook"
  fi
  "$ansible_playbook" -i "$INVENTORY" playbook.yml \
    -e cloud1_domain= -e cloud1_tls_mode=selfsigned

  for i in $(seq "$count"); do
    ip="$NET.$((9 + i))"
    ssh "${SSH_OPTS[@]}" "root@$ip" 'bash -s' <scripts/eval-check.sh
    echo
    echo "WordPress:  https://$ip/        (admin: https://$ip/wp-admin/)"
    echo "phpMyAdmin: https://$ip/phpmyadmin/"
    echo "SSH:        ssh -i $KEY root@$ip"
  done
  echo
  echo "Logins (from .env):"
  grep -E '^(MYSQL|WP)_' .env
}

down() {
  local name
  for name in $(vm_names); do
    VBoxManage controlvm "$name" poweroff >/dev/null 2>&1 && sleep 3
    VBoxManage unregistervm "$name" --delete >/dev/null
    rm -rf "${CACHE:?}/$name"
    echo "Deleted $name"
  done
  rm -f "$INVENTORY"
}

# Two runs at once fight over the same VMs (apt lock errors): allow only one.
# flock -o keeps the lock away from the VM processes that outlive this script.
if [[ -z "${CLOUD1_LOCKED:-}" ]]; then
  rc=0
  CLOUD1_LOCKED=1 flock -n -o -E 75 "$ROOT/scripts/local-vm.sh" "$0" "$@" || rc=$?
  ((rc != 75)) || echo "another local-vm.sh is already running; wait for it to finish" >&2
  exit "$rc"
fi

case "${1:-}" in
  up) up "${2:-1}" ;;
  down) down ;;
  *)
    echo "usage: $0 up [count] | down" >&2
    exit 2
    ;;
esac
