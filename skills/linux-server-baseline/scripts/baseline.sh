#!/usr/bin/env bash
# Idempotent Linux server baseline. See ../SKILL.md for the full procedure.
#
# Steps 0-2 (packages, user "sean", SSH key) always run.
# Hardening (disable root/password login) runs ONLY with --i-verified, after you confirm a fresh
# "sean" SSH login works. That gate exists so you cannot lock yourself out.
set -euo pipefail

NEW_USER=sean
SSH_PORT=22
APP_PORTS=""
PUBKEY_FILE=""
ENABLE_FORWARD=0
VERIFIED=0
DRY_RUN=0
SKIP_UPDATE=0
REBOOT_REQUIRED=0
HOSTNAME_PLATFORM=""
HOSTNAME_REGION=""

usage() {
  echo "usage: baseline.sh [--ssh-port N] [--app-ports '80 443'] [--pubkey-file PATH]"
  echo "                   [--forward] [--i-verified] [--dry-run] [--skip-update]"
  echo "                   [--platform NAME] [--region CODE]"
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ssh-port)     SSH_PORT="$2"; shift 2 ;;
    --app-ports)    APP_PORTS="$2"; shift 2 ;;
    --pubkey-file)  PUBKEY_FILE="$2"; shift 2 ;;
    --platform)     HOSTNAME_PLATFORM="$2"; shift 2 ;;
    --region)       HOSTNAME_REGION="$2"; shift 2 ;;
    --forward)      ENABLE_FORWARD=1; shift ;;
    --i-verified)   VERIFIED=1; shift ;;
    --dry-run)      DRY_RUN=1; shift ;;
    --skip-update)  SKIP_UPDATE=1; shift ;;
    -h|--help)      usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage; exit 2 ;;
  esac
done

run() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "+ $*"
  else
    "$@"
  fi
}

[ "$(id -u)" = 0 ] || { echo "run as root (or with sudo)"; exit 1; }

# ---- Step 0: detect family -------------------------------------------------
. /etc/os-release
case "$ID $ID_LIKE" in
  *debian*|*ubuntu*)        FAMILY=debian ;;
  *rhel*|*fedora*|*centos*) FAMILY=rhel ;;
  *arch*)                   FAMILY=arch ;;
  *suse*)                   FAMILY=suse ;;
  *) echo "unknown family: $ID"; exit 1 ;;
esac
echo "family: $FAMILY"

case "$FAMILY" in
  debian) ADMIN_GROUP=sudo; SSHD_UNIT=ssh ;;
  *)      ADMIN_GROUP=wheel; SSHD_UNIT=sshd ;;
esac
# ---- Step 1b: hostname "<distro3>-<platform>-<region>" ---------------------
if [ -n "$HOSTNAME_PLATFORM" ] && [ -n "$HOSTNAME_REGION" ]; then
  case "$ID" in
    ubuntu)          DISTRO3=ubu ;;
    debian|raspbian) DISTRO3=deb ;;
    centos)          DISTRO3=cen ;;
    rocky)           DISTRO3=roc ;;
    almalinux)       DISTRO3=alm ;;
    fedora)          DISTRO3=fed ;;
    arch)            DISTRO3=arc ;;
    opensuse*|sles)  DISTRO3=sus ;;
    *)               DISTRO3=$(printf "%s" "$ID" | cut -c1-3) ;;
  esac
  NEW_HOSTNAME="$DISTRO3-$HOSTNAME_PLATFORM-$HOSTNAME_REGION"
  run hostnamectl set-hostname "$NEW_HOSTNAME"
  if grep -q "^127.0.1.1" /etc/hosts; then
    run sed -i "s/^127.0.1.1.*/127.0.1.1 $NEW_HOSTNAME/" /etc/hosts
  else
    echo "127.0.1.1 $NEW_HOSTNAME" >> /etc/hosts
  fi
  echo "hostname set to $NEW_HOSTNAME"
else
  echo "hostname unchanged (pass --platform and --region to set <distro3>-<platform>-<region>)"
fi

# ---- Step 1: base packages -------------------------------------------------
case "$FAMILY" in
  debian) run apt-get update -y && run apt-get install -y zsh git curl wget vim htop jq fail2ban chrony ;;
  rhel)   run dnf install -y zsh git curl wget vim htop jq fail2ban chrony || true ;;
  arch)   run pacman -Sy --noconfirm zsh git curl wget vim htop jq fail2ban chrony ;;
  suse)   run zypper --non-interactive install zsh git curl wget vim htop jq fail2ban chrony ;;
esac

# ---- Step 1c: common tools (fastfetch, official Speedtest CLI) -------------
case "$FAMILY" in
  debian) run apt-get install -y fastfetch || run apt-get install -y neofetch ;;
  rhel)   run dnf install -y fastfetch || run dnf install -y neofetch ;;
  arch)   run pacman -S --noconfirm fastfetch || run pacman -S --noconfirm neofetch ;;
  suse)   run zypper --non-interactive install fastfetch || run zypper --non-interactive install neofetch ;;
esac

if command -v speedtest >/dev/null 2>&1 && speedtest --version 2>/dev/null | grep -qi ookla; then
  echo "official Speedtest CLI already installed"
else
  case "$FAMILY" in
    debian)
      run sh -c 'curl -s https://packagecloud.io/install/repositories/ookla/speedtest-cli/script.deb.sh | bash'
      run apt-get install -y speedtest
      ;;
    rhel)
      run sh -c 'curl -s https://packagecloud.io/install/repositories/ookla/speedtest-cli/script.rpm.sh | bash'
      run dnf install -y speedtest
      ;;
    arch|suse)
      SP_ARCH=$(uname -m); case "$SP_ARCH" in aarch64|arm64) SP_ARCH=aarch64 ;; *) SP_ARCH=x86_64 ;; esac
      run sh -c "curl -sL https://install.speedtest.net/app/cli/ookla-speedtest-1.2.0-linux-${SP_ARCH}.tgz | tar xz -C /usr/local/bin speedtest"
      ;;
  esac
fi

# ---- Step 2: user "sean" + passwordless sudo + SSH key ---------------------
if ! id -u "$NEW_USER" >/dev/null 2>&1; then
  run useradd -m -s "$(command -v zsh)" "$NEW_USER"
fi
run usermod -aG "$ADMIN_GROUP" "$NEW_USER"

SUDOERS_FILE="/etc/sudoers.d/90-$NEW_USER"
echo "$NEW_USER ALL=(ALL) NOPASSWD:ALL" > "$SUDOERS_FILE"
chmod 440 "$SUDOERS_FILE"
visudo -cf "$SUDOERS_FILE" || { echo "sudoers validation failed"; exit 1; }

if [ -z "$PUBKEY_FILE" ]; then
  for cand in "$HOME/.ssh/id_ed25519.pub" "/root/.ssh/id_ed25519.pub"; do
    [ -f "$cand" ] && PUBKEY_FILE="$cand" && break
  done
fi
if [ -n "$PUBKEY_FILE" ] && [ -f "$PUBKEY_FILE" ]; then
  install -d -m700 -o "$NEW_USER" -g "$NEW_USER" "/home/$NEW_USER/.ssh"
  touch "/home/$NEW_USER/.ssh/authorized_keys"
  grep -qF "$(cat "$PUBKEY_FILE")" "/home/$NEW_USER/.ssh/authorized_keys" || \
    cat "$PUBKEY_FILE" >> "/home/$NEW_USER/.ssh/authorized_keys"
  chmod 600 "/home/$NEW_USER/.ssh/authorized_keys"
  chown "$NEW_USER:$NEW_USER" "/home/$NEW_USER/.ssh/authorized_keys"
  echo "installed key from $PUBKEY_FILE"
else
  echo "no pubkey found; pass --pubkey-file PATH" >&2
fi

# ---- Gate ------------------------------------------------------------------
if [ "$VERIFIED" != 1 ]; then
  cat <<GATE
=== GATE ===
Now verify from another machine, in a NEW connection:
  ssh -o PreferredAuthentications=publickey $NEW_USER@<server>
  sudo -n true && echo 'sudo ok'
Then re-run with --i-verified to apply hardening (disable root + password login),
firewall, fail2ban, sysctl tuning, swap, Docker and a full system update
(add --skip-update to keep the image pinned and unpatched).
GATE
  exit 0
fi

# ---- Step 4: sshd hardening ------------------------------------------------
DROPIN=/etc/ssh/sshd_config.d/01-hardening.conf
mkdir -p /etc/ssh/sshd_config.d
cat > "$DROPIN" <<SSHD
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
UseDNS no
MaxAuthTries 6
LoginGraceTime 120
ClientAliveInterval 120
ClientAliveCountMax 3
SSHD
if ! grep -Rqs 'sshd_config.d' /etc/ssh/sshd_config; then
  echo "WARN: /etc/ssh/sshd_config does not Include sshd_config.d — append $DROPIN manually"
fi
if [ "$(sshd -T 2>/dev/null | awk '/^port /{print $2; exit}')" != "$SSH_PORT" ]; then
  echo "Port $SSH_PORT" >> "$DROPIN"
fi
sshd -t && run systemctl reload "$SSHD_UNIT"
run passwd -l root

# ---- Step 5: firewall ------------------------------------------------------
if command -v ufw >/dev/null; then
  run ufw default deny incoming
  run ufw default allow outgoing
  run ufw default deny routed
  run ufw allow "$SSH_PORT"/tcp comment ssh
  for p in $APP_PORTS; do run ufw allow "$p" comment app; done
  run ufw allow from 10.0.0.0/8 comment 'vpc private'
  run ufw allow from 172.16.0.0/12 comment 'docker/private'
  run ufw --force enable
elif command -v firewall-cmd >/dev/null; then
  run firewall-cmd --permanent --add-port="$SSH_PORT"/tcp
  for p in $APP_PORTS; do run firewall-cmd --permanent --add-port="$p"; done
  run firewall-cmd --permanent --zone=trusted --add-source=10.0.0.0/8
  run firewall-cmd --permanent --zone=trusted --add-source=172.16.0.0/12
  run firewall-cmd --reload
else
  echo "WARN: no ufw/firewalld; add nftables rules for $SSH_PORT/tcp yourself"
fi

# ---- Step 6: fail2ban ------------------------------------------------------
mkdir -p /etc/fail2ban
BANACT=nftables
command -v firewall-cmd >/dev/null && BANACT=firewallcmd-ipset
cat > /etc/fail2ban/jail.local <<F2B
[DEFAULT]
backend = systemd
banaction = $BANACT
banaction_allports = $BANACT[type=allports]

[sshd]
enabled = true
F2B
run systemctl enable --now fail2ban

# ---- Step 7: BBR + TCP tuning ---------------------------------------------
echo tcp_bbr > /etc/modules-load.d/bbr.conf
run modprobe tcp_bbr
cat > /etc/sysctl.d/99-network-tune.conf <<SYS
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.core.somaxconn = 8192
net.core.netdev_max_backlog = 16384
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_intvl = 30
net.ipv4.tcp_keepalive_probes = 5
SYS
if [ "$ENABLE_FORWARD" = 1 ]; then
  echo 'net.ipv4.ip_forward = 1' >> /etc/sysctl.d/99-network-tune.conf
fi
run sysctl --system

# ---- Step 8: swap ----------------------------------------------------------
if ! swapon --show | grep -q swapfile; then
  if [ ! -f /swapfile ]; then
    run fallocate -l 2G /swapfile || run dd if=/dev/zero of=/swapfile bs=1M count=2048
    chmod 600 /swapfile
    run mkswap /swapfile
  fi
  run swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
echo 'vm.swappiness=10' > /etc/sysctl.d/99-swap.conf
run sysctl -w vm.swappiness=10
run systemctl mask --now systemd-timesyncd || true
run systemctl enable --now chrony

# ---- Step 9: updates + docker ---------------------------------------------
case "$FAMILY" in
  debian)
    run apt-get install -y unattended-upgrades
    printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' \
      > /etc/apt/apt.conf.d/20auto-upgrades
    ;;
  rhel) run dnf install -y dnf-automatic && run systemctl enable --now dnf-automatic.timer ;;
esac
if command -v docker >/dev/null; then
  run usermod -aG docker "$NEW_USER"
  run systemctl enable --now docker
fi

# ---- Step 10: system update (default on; --skip-update to skip) ------------
if [ "$SKIP_UPDATE" = 1 ]; then
  echo "system update SKIPPED (--skip-update) — box is unpatched on purpose"
else
  sh -c 'uname -r' > /root/pre-update-kernel.txt 2>/dev/null || true
  case "$FAMILY" in
    debian) run apt-get update -y && run env DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade ;;
    rhel)   run dnf -y upgrade ;;
    arch)   run pacman -Syu --noconfirm ;;
    suse)   run zypper --non-interactive update ;;
  esac
  if [ -f /var/run/reboot-required ]; then
    REBOOT_REQUIRED=1
  elif [ "$FAMILY" = rhel ] && command -v dnf >/dev/null 2>&1 && ! dnf needs-restarting -r >/dev/null 2>&1; then
    REBOOT_REQUIRED=1
  fi
  echo "system update finished (previous kernel recorded in /root/pre-update-kernel.txt)"
  [ "$REBOOT_REQUIRED" = 1 ] && echo "REBOOT REQUIRED — agree with the user before rebooting"
fi

# ---- Step 11: verify -------------------------------------------------------
echo '=== verify ==='
if [ "$SKIP_UPDATE" = 1 ]; then
  echo "update: SKIPPED (unpatched by request)"
elif [ "$REBOOT_REQUIRED" = 1 ]; then
  echo "update: APPLIED — REBOOT REQUIRED before this box is considered baselined"
else
  echo "update: APPLIED"
fi
sshd -T 2>/dev/null | grep -Ei 'permitrootlogin|passwordauthentication|kbdinteractive' || true
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc 2>/dev/null || true
swapon --show || true
echo "--- tools ---"
{ fastfetch --version 2>/dev/null || neofetch --version 2>/dev/null || echo "fastfetch/neofetch: missing"; } | head -1
curl --version 2>/dev/null | head -1 || echo "curl: missing"
speedtest --version 2>/dev/null | head -1 || echo "speedtest (official): missing"
echo "done. Open a NEW connection as $NEW_USER before closing this session."
