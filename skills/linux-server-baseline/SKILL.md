---
name: linux-server-baseline
description: Provision and harden a fresh Linux server (Debian/Ubuntu, RHEL family, Arch, openSUSE) to a standard ops baseline — creates the admin user "sean" with passwordless sudo, key-only SSH, hardened sshd, firewall, fail2ban, BBR/TCP tuning, swap and automatic security updates. Use when setting up a new Linux VPS/server, or when auditing SSH, firewall, fail2ban and kernel/network settings on an existing one.
metadata:
  short-description: Harden and provision a new Linux server
---

# Linux Server Baseline

Bring a fresh Linux box to a standard, portable ops baseline. Steps are ordered and idempotent —
safe to re-run. Detect the OS family first; most commands are identical, and the differences are
the package manager, the admin group name, the firewall implementation and a few service names.

## Before you start

| Var | Meaning | Default |
|---|---|---|
| `NEW_USER` | admin login user | **`sean`** (fixed) |
| `SSH_PORT` | sshd listen port | `22` |
| `PUBKEY` | ed25519 public key to install | ask the user |
| `APP_PORTS` | extra inbound ports to open | none |
| `PLATFORM` | hostname platform segment | ask the user |
| `REGION` | hostname region segment | ask the user |
| `UPDATE` | full system update before the final verify | on (skip with `--skip-update`) |

Two habits that prevent lockouts:

- Keep the current SSH session open until a **fresh** connection with the new config succeeds.
- Always validate sshd (`sshd -t`) before reloading, and open the SSH port in the firewall **before** enabling it.

## Step 0 — Detect the OS family

~~~bash
. /etc/os-release
case "$ID $ID_LIKE" in
  *debian*|*ubuntu*)        FAMILY=debian ;;   # apt,  sudo group
  *rhel*|*fedora*|*centos*) FAMILY=rhel   ;;   # dnf, wheel group, SELinux, firewalld
  *arch*)                   FAMILY=arch   ;;   # pacman, wheel group
  *suse*)                   FAMILY=suse   ;;   # zypper, wheel group
  *) echo "unknown family: $ID"; exit 1 ;;
esac
~~~

| | debian | rhel | arch | suse |
|---|---|---|---|---|
| package mgr | `apt` | `dnf` (`yum` on EL7) | `pacman` | `zypper` |
| admin group | `sudo` | `wheel` | `wheel` | `wheel` |
| firewall | ufw | firewalld (or nftables) | nftables/ufw | firewalld |
| sshd service | `ssh` | `sshd` | `sshd` | `sshd` |
| time sync | chrony (or systemd-timesyncd) | chrony | chrony | chrony |

Package-name differences and per-family specifics live in [references/os-matrix.md](references/os-matrix.md).

## Step 1 — Base packages and shell

~~~bash
# debian
sudo apt update && sudo apt install -y zsh git curl wget vim htop jq fail2ban chrony
# rhel
sudo dnf install -y zsh git curl wget vim htop jq fail2ban chrony   # fail2ban needs EPEL
# arch
sudo pacman -Sy --noconfirm zsh git curl wget vim htop jq fail2ban chrony
# suse
sudo zypper --non-interactive install zsh git curl wget vim htop jq fail2ban chrony
~~~

oh-my-zsh for the admin user (theme `gallifrey`, `plugins=(git)`), then set the login shell:

~~~bash
sudo -u "$NEW_USER" sh -c '[ -d "$HOME/.oh-my-zsh" ] || git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"'
sudo chsh -s "$(command -v zsh)" "$NEW_USER"
~~~

## Step 1b — Hostname

Set a normalized hostname so every box is identifiable at a glance.

Format: **`<distro3>-<platform>-<region>`**, all lowercase — e.g. `ubu-baidu-cn`, `ubu-gcp-tw`.

| Part | Meaning | Examples |
|---|---|---|
| `distro3` | first three letters of the distro | `ubu` ubuntu, `deb` debian, `cen` centos, `roc` rocky, `alm` almalinux, `fed` fedora, `arc` arch, `sus` opensuse |
| `platform` | provider / owner | `gcp`, `aws`, `ali`, `baidu`, `hz`, `vultr`, `dmit` |
| `region` | country / region code | `cn`, `tw`, `hk`, `jp`, `sg`, `us`, `de` |

Pick `platform` and `region` with the user; derive `distro3` from the detected family (see the table
above — do not slice the distro name by string position, map it explicitly).

~~~bash
case "$ID" in
  ubuntu)          DISTRO3=ubu ;;
  debian|raspbian) DISTRO3=deb ;;
  centos)          DISTRO3=cen ;;
  rocky)           DISTRO3=roc ;;
  almalinux)       DISTRO3=alm ;;
  fedora)          DISTRO3=fed ;;
  arch)            DISTRO3=arc ;;
  opensuse*|sles)  DISTRO3=sus ;;
  *)               DISTRO3=$(printf '%s' "$ID" | cut -c1-3) ;;
esac
PLATFORM=<platform>          # e.g. gcp
REGION=<region>              # e.g. tw
NEW_HOSTNAME="$DISTRO3-$PLATFORM-$REGION"

sudo hostnamectl set-hostname "$NEW_HOSTNAME"
# keep /etc/hosts pointed at the new name
if grep -q '^127.0.1.1' /etc/hosts; then
  sudo sed -i "s/^127.0.1.1.*/127.0.1.1 $NEW_HOSTNAME/" /etc/hosts
else
  echo "127.0.1.1 $NEW_HOSTNAME" | sudo tee -a /etc/hosts
fi
hostnamectl | grep -i 'static hostname'   # verify
~~~

The change does not affect the live SSH session. It applies to new logins and after a reboot; no
restart is required.

## Step 1c — Common tools: fastfetch and the official Speedtest CLI

**fastfetch** — the maintained system-info tool. `neofetch` was archived in 2024, so keep it only
as a fallback where `fastfetch` is not packaged:

~~~bash
sudo apt-get install -y fastfetch || sudo apt-get install -y neofetch      # debian / ubuntu
sudo dnf install -y fastfetch || sudo dnf install -y neofetch             # rhel / fedora
sudo pacman -S --noconfirm fastfetch || sudo pacman -S --noconfirm neofetch   # arch
sudo zypper --non-interactive install fastfetch || \
  sudo zypper --non-interactive install neofetch                         # suse
fastfetch --version
~~~

**Speedtest CLI — use the official Ookla build.** Do **not** install `speedtest-cli` (the unofficial
Python client): it picks different servers and reports different numbers, and the two get mixed up.

~~~bash
# debian / ubuntu — official packagecloud repo
sudo apt-get install -y curl
curl -s https://packagecloud.io/install/repositories/ookla/speedtest-cli/script.deb.sh | sudo bash
sudo apt-get install -y speedtest

# rhel / fedora / centos — official packagecloud repo
curl -s https://packagecloud.io/install/repositories/ookla/speedtest-cli/script.rpm.sh | sudo bash
sudo dnf install -y speedtest          # `yum` on EL7

# arch / suse — no official repo: use the official tarball
arch=$(uname -m); case "$arch" in aarch64|arm64) arch=aarch64 ;; *) arch=x86_64 ;; esac
curl -sL "https://install.speedtest.net/app/cli/ookla-speedtest-1.2.0-linux-$arch.tgz" | \
  sudo tar xz -C /usr/local/bin speedtest

speedtest --version     # expect "Speedtest by Ookla ..."
~~~

Notes:

- The CLI accepts its licence on first use: `speedtest --accept-license --accept-gdpr`. Run a real
  measurement **only when the user asks** — it consumes bandwidth.
- `speedtest --json` gives machine-readable output for trend collection.
- The Ookla build is proprietary and redistribution is restricted: install it on the host, never
  vendor the binary into images or repos.
- If an old or unofficial `speedtest` / `speedtest-cli` is already present, remove it first —
  non-official binaries conflict (`sudo apt-get remove speedtest-cli`, `sudo yum remove speedtest`).

## Step 2 — Create "sean" with passwordless sudo (root still allowed here)

Order matters: create the user and install the key while root/password login is still open.

~~~bash
id -u "$NEW_USER" >/dev/null 2>&1 || sudo useradd -m -s "$(command -v zsh)" "$NEW_USER"
sudo usermod -aG "$([ "$FAMILY" = debian ] && echo sudo || echo wheel)" "$NEW_USER"
echo "$NEW_USER ALL=(ALL) NOPASSWD:ALL" | sudo tee "/etc/sudoers.d/90-$NEW_USER"
sudo chmod 440 "/etc/sudoers.d/90-$NEW_USER"
sudo visudo -cf "/etc/sudoers.d/90-$NEW_USER"     # must validate before it takes effect

sudo install -d -m700 -o "$NEW_USER" -g "$NEW_USER" "/home/$NEW_USER/.ssh"
echo "$PUBKEY" | sudo tee -a "/home/$NEW_USER/.ssh/authorized_keys"
sudo chmod 600 "/home/$NEW_USER/.ssh/authorized_keys"
sudo chown "$NEW_USER:$NEW_USER" "/home/$NEW_USER/.ssh/authorized_keys"
~~~

## Step 3 — Verify a fresh login as "sean" (gate)

From your own machine, open a **new** terminal and a **new** connection (do not reuse the current
session):

~~~bash
ssh -o PreferredAuthentications=publickey sean@<server>
# once in:
sudo -n true && echo 'sudo ok'   # passwordless sudo works
id                               # confirms membership in sudo/wheel
~~~

If this fails, **stop** — do not continue to Step 4.

## Step 4 — Only after verification: disable root login and password auth

Prefer a drop-in, but confirm the main config includes it first
(`grep -R 'sshd_config.d' /etc/ssh/sshd_config`); on old RHEL/EL8 it may not, so append the same
block to `/etc/ssh/sshd_config` instead. Drop-in `/etc/ssh/sshd_config.d/01-hardening.conf`:

~~~
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
UseDNS no
MaxAuthTries 6
LoginGraceTime 120
ClientAliveInterval 120
ClientAliveCountMax 3
~~~

~~~bash
sudo sshd -t && sudo systemctl reload "$([ "$FAMILY" = debian ] && echo ssh || echo sshd)"   # reload, not restart
sudo passwd -l root
~~~

On an SELinux host with a non-default `SSH_PORT`: `sudo semanage port -a -t ssh_port_t -p tcp "$SSH_PORT"`.
Then open one more fresh `sean` connection; only after it works, close the old root session.

## Step 4b — Point the local ~/.ssh/config at "sean"

Run this on the machine you connect **from** (e.g. your laptop). Update the existing `Host` entry,
or add one if missing:

~~~bash
HOST_ALIAS=<server-alias>
if grep -qE "^Host .*$HOST_ALIAS" ~/.ssh/config 2>/dev/null; then
  echo "edit ~/.ssh/config: set 'User sean' inside the Host $HOST_ALIAS block"
else
  cat >> ~/.ssh/config <<EOF

Host $HOST_ALIAS
    HostName <host-or-ip>
    User sean
    IdentityFile ~/.ssh/id_ed25519
    ServerAliveInterval 60
    ServerAliveCountMax 3
EOF
fi
ssh -G "$HOST_ALIAS" | grep -E '^(user|hostname) '   # expect: user sean
~~~

## Step 5 — Firewall

Open the SSH port **first**, then enable.

~~~bash
if command -v ufw >/dev/null; then                    # debian, or arch with ufw
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw default deny routed
  sudo ufw logging on
  sudo ufw allow "$SSH_PORT"/tcp comment 'ssh'
  for p in $APP_PORTS; do sudo ufw allow "$p" comment 'app'; done
  sudo ufw allow from 10.0.0.0/8 comment 'vpc private'
  sudo ufw allow from 172.16.0.0/12 comment 'docker/private'
  sudo ufw --force enable
elif command -v firewall-cmd >/dev/null; then        # rhel, suse
  sudo firewall-cmd --permanent --add-port="$SSH_PORT"/tcp
  for p in $APP_PORTS; do sudo firewall-cmd --permanent --add-port="$p"; done
  sudo firewall-cmd --permanent --zone=trusted --add-source=10.0.0.0/8
  sudo firewall-cmd --permanent --zone=trusted --add-source=172.16.0.0/12
  sudo firewall-cmd --reload
else                                                 # raw nftables fallback
  echo "no ufw/firewalld — write nftables rules for $SSH_PORT/tcp and enable the nftables service"
fi
~~~

## Step 6 — fail2ban

`/etc/fail2ban/jail.local` (backend `systemd` is correct on any systemd host):

~~~ini
[DEFAULT]
backend = systemd
banaction = nftables
banaction_allports = nftables[type=allports]

[sshd]
enabled = true
~~~

On a firewalld host use `banaction = firewallcmd-ipset` instead of `nftables`.

~~~bash
sudo systemctl enable --now fail2ban && sudo fail2ban-client status sshd
~~~

## Step 7 — BBR + TCP/network tuning

~~~bash
echo tcp_bbr | sudo tee /etc/modules-load.d/bbr.conf
sudo modprobe tcp_bbr
~~~

Single file `/etc/sysctl.d/99-network-tune.conf` (do **not** split — filename ordering silently overrides):

~~~ini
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
~~~

Add `net.ipv4.ip_forward = 1` only when the box routes/proxies traffic.

~~~bash
sudo sysctl --system
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc     # verify LIVE values
tc qdisc show dev "$(ip -o -4 route show to default | awk '{print $5; exit}')"   # expect fq
~~~

## Step 8 — Swap

~~~bash
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile
grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
echo 'vm.swappiness=10' | sudo tee /etc/sysctl.d/99-swap.conf
sudo systemctl mask --now systemd-timesyncd 2>/dev/null; sudo systemctl enable --now chrony
~~~

## Step 9 — Automatic security updates, clock, Docker

~~~bash
# debian
sudo apt install -y unattended-upgrades
cat <<'APT' | sudo tee /etc/apt/apt.conf.d/20auto-upgrades
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
# rhel
sudo dnf install -y dnf-automatic && sudo systemctl enable --now dnf-automatic.timer
# arch / suse: enable the distro's native update timer
~~~

Docker from the distro package where reasonable, else Docker's official repo; then add the admin user:

~~~bash
sudo usermod -aG docker "$NEW_USER"
sudo systemctl enable --now docker
~~~

## Step 10 — Update the system (default on, skippable)

Fresh cloud images are usually months old and carry known CVEs. The index is refreshed early
(Step 1); run the **full upgrade here — before the final verification** — so the state you verify
is the state you ship.

Skip it when you want a reproducible, pinned state: pass `--skip-update`, and say "unpatched by
request" in the report instead of calling the box baselined.

~~~bash
# record what you are about to change, for rollback / comparison
sudo sh -c 'uname -r' | sudo tee /root/pre-update-kernel.txt

# debian
sudo apt-get update && sudo DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade
# rhel: sudo dnf -y upgrade
# arch: sudo pacman -Syu --noconfirm
# suse: sudo zypper --non-interactive update

# a kernel / systemd / glibc update needs a reboot — detect it, do NOT reboot silently
[ -f /var/run/reboot-required ] && echo 'REBOOT REQUIRED' || true     # debian
sudo dnf needs-restarting -r 2>/dev/null || true                      # rhel
~~~

Rules:

- **Never reboot silently.** Tell the user the box needs a reboot and what will be interrupted,
  then reboot once — only after they agree.
- `exit 0` means the command finished, not that the upgrade succeeded. The final verification
  (Step 11) is what proves it; if a reboot happened, run it **after** the reboot.
- Keep the current session open until a fresh `sean` login works — a kernel update plus sshd
  reload is exactly when a lockout would show up.

## Step 11 — Verify

~~~bash
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|kbdinteractive'
sudo -l -U "$NEW_USER"                       # expect (ALL) NOPASSWD: ALL
sudo ufw status verbose 2>/dev/null || sudo firewall-cmd --list-all
sudo fail2ban-client status
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc
swapon --show && free -h && timedatectl
hostnamectl | grep -i 'static hostname'   # expect <distro3>-<platform>-<region>
docker --version
~~~

Then open one final fresh connection as `sean`, confirm key login + passwordless sudo, and only then
close any old session.

## Notes

- Default admin user differs per image; this baseline fixes it to `sean`.
- Keep sysctl tuning in a single file: on some hosts a second `99-*.conf` sorted later silently
  overrides the first, leaving `somaxconn`/backlogs lower than intended. Always verify **live** values.
- App ports (proxy/caddy/etc.) are not opened by default — the baseline exposes only SSH.
- Fresh images are usually months old: the full update runs right before the final verify on
  purpose, so what you verified is what you ship. `--skip-update` yields a pinned but unpatched
  state — report it as such.
